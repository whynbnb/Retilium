import Foundation
import Darwin

/// Unprivileged ICMP echo sweep built on macOS datagram ICMP sockets (`SOCK_DGRAM` + `IPPROTO_ICMP`).
/// A single non-blocking socket sends requests to the whole subnet and collects replies in a poll loop,
/// which is dramatically lighter than spawning `ping` processes or one thread per host.
enum ICMPPinger {
    struct Reply: Sendable {
        let host: UInt32
        let rttMilliseconds: Double
    }

    static func sweep(
        hosts: [UInt32],
        timeout: TimeInterval,
        cancellation: ScanCancellation? = nil
    ) async -> [UInt32: Double] {
        guard !hosts.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: sweepSync(hosts: hosts, timeout: timeout, cancellation: cancellation))
            }
        }
    }

    static func ping(ip: String, timeout: TimeInterval = 0.8) async -> Double? {
        guard let value = IPv4.parse(ip) else { return nil }
        let result = await sweep(hosts: [value], timeout: timeout)
        return result[value]
    }

    // MARK: Blocking core (runs on a background thread)

    private struct Pending {
        let host: UInt32
        let sentAt: Double
    }

    private static func monotonicNow() -> Double {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000.0
    }

    /// Builds an ICMPv4 echo request with the sequence number in the standard sequence field
    /// (bytes 6–7). The identifier is left zero because unprivileged ping sockets let the kernel
    /// rewrite it; replies are matched by sequence + source address.
    static func makeEchoRequest(sequence: UInt16) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 32)
        packet[0] = 8 // ICMP echo request
        packet[1] = 0
        packet[6] = UInt8(sequence >> 8)
        packet[7] = UInt8(sequence & 0xFF)
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xFF)
        return packet
    }

    /// Parses an ICMPv4 echo reply (with or without a leading IPv4 header) and returns its
    /// sequence number. Returns nil for other ICMP message types.
    static func parseEchoReply(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt16? {
        guard let base = bytes.baseAddress, bytes.count >= 8 else { return nil }
        var offset = 0
        if bytes.count >= 20, (base[0] >> 4) == 4 {
            let headerLength = Int(base[0] & 0x0F) * 4
            guard headerLength >= 20 else { return nil }
            offset = headerLength
        }
        guard offset >= 0, bytes.count >= offset + 8, base[offset] == 0 else { return nil } // echo reply
        return (UInt16(base[offset + 6]) << 8) | UInt16(base[offset + 7])
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0
        while index + 1 < bytes.count {
            sum += (UInt32(bytes[index]) << 8) | UInt32(bytes[index + 1])
            index += 2
        }
        if index < bytes.count {
            sum += UInt32(bytes[index]) << 8
        }
        while (sum >> 16) != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        return ~UInt16(sum & 0xFFFF)
    }

    private static func sweepSync(hosts: [UInt32], timeout: TimeInterval, cancellation: ScanCancellation?) -> [UInt32: Double] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return [:] }
        defer { close(fd) }

        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        var receiveBuffer: Int32 = 2 << 20
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &receiveBuffer, socklen_t(MemoryLayout<Int32>.size))

        let uniqueHosts = Array(Set(hosts))
        let start = monotonicNow()
        let deadline = start + timeout
        var sequence: UInt16 = 0
        var pending: [UInt16: Pending] = [:]
        pending.reserveCapacity(uniqueHosts.count * 2)
        var results: [UInt32: Double] = [:]
        results.reserveCapacity(uniqueHosts.count / 2 + 1)

        func transmit(to host: UInt32, now: Double) {
            sequence &+= 1
            if sequence == 0 { sequence = 1 }
            let packet = makeEchoRequest(sequence: sequence)

            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = 0
            address.sin_addr = in_addr(s_addr: host.bigEndian)
            let sent = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(fd, packet, packet.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if sent > 0 {
                pending[sequence] = Pending(host: host, sentAt: now)
            }
        }

        // Spread large sweeps over a few short windows so Wi-Fi drivers and ARP queues are not flooded.
        let windowSize = uniqueHosts.count > 1024 ? 512 : 128
        let windowPause: Double = uniqueHosts.count > 1024 ? 0.012 : 0.02
        var index = 0
        while index < uniqueHosts.count {
            if cancellation?.isCancelled == true { return results }
            let end = min(index + windowSize, uniqueHosts.count)
            let now = monotonicNow()
            for host in uniqueHosts[index..<end] {
                transmit(to: host, now: now)
            }
            index = end
            if index < uniqueHosts.count {
                let remaining = deadline - monotonicNow()
                if remaining <= 0.02 { break }
                usleep(useconds_t(min(windowPause, remaining) * 1_000_000))
            }
        }

        var resent = false
        let resendAt = start + timeout * 0.42
        var buffer = [UInt8](repeating: 0, count: 2048)

        while true {
            if cancellation?.isCancelled == true { break }
            let now = monotonicNow()
            if now >= deadline || results.count == uniqueHosts.count { break }

            if !resent, now >= resendAt {
                resent = true
                // Retry hosts that have not answered yet (UDP-like ICMP can drop under load).
                var unanswered: [UInt32] = []
                var seen = Set<UInt32>()
                for item in pending.values where results[item.host] == nil {
                    if seen.insert(item.host).inserted { unanswered.append(item.host) }
                }
                var cursor = 0
                while cursor < unanswered.count {
                    if cancellation?.isCancelled == true { break }
                    let remaining = deadline - monotonicNow()
                    if remaining <= 0.02 { break }
                    let end = min(cursor + windowSize, unanswered.count)
                    let batchNow = monotonicNow()
                    for host in unanswered[cursor..<end] {
                        transmit(to: host, now: batchNow)
                    }
                    cursor = end
                    if cursor < unanswered.count {
                        usleep(useconds_t(min(windowPause, max(0, deadline - monotonicNow())) * 1_000_000))
                    }
                }
            }

            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let waitMilliseconds = Int32(max(1, min(20, (deadline - now) * 1000)))
            let polled = poll(&descriptor, 1, waitMilliseconds)
            if polled < 0 {
                if errno == EINTR { continue }
                break
            }
            guard polled > 0 else { continue }

            while true {
                var source = sockaddr_in()
                var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &source) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                        recvfrom(fd, &buffer, buffer.count, 0, sockaddrPointer, &sourceLength)
                    }
                }
                if count <= 0 { break }

                let sourceIP = UInt32(bigEndian: source.sin_addr.s_addr)
                let replySequence = buffer.withUnsafeBufferPointer { pointer in
                    parseEchoReply(UnsafeBufferPointer(start: pointer.baseAddress, count: count))
                }
                guard let replySequence, let item = pending[replySequence], item.host == sourceIP else { continue }
                if results[sourceIP] == nil {
                    results[sourceIP] = max(0, (monotonicNow() - item.sentAt) * 1000)
                }
            }
        }
        return results
    }
}
