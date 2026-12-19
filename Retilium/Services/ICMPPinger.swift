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

    static func sweep(hosts: [UInt32], timeout: TimeInterval) async -> [UInt32: Double] {
        guard !hosts.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: sweepSync(hosts: hosts, timeout: timeout))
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

    private static func sweepSync(hosts: [UInt32], timeout: TimeInterval) -> [UInt32: Double] {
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
            var packet = [UInt8](repeating: 0, count: 32)
            packet[0] = 8 // ICMP echo request
            packet[1] = 0
            // The kernel rewrites the identifier for unprivileged ping sockets; we match on sequence + source.
            packet[4] = UInt8(sequence >> 8)
            packet[5] = UInt8(sequence & 0xFF)
            packet[6] = 0
            packet[7] = 1
            let sum = checksum(packet)
            packet[2] = UInt8(sum >> 8)
            packet[3] = UInt8(sum & 0xFF)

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
        let windowSize = uniqueHosts.count > 1024 ? 512 : 96
        let windowPause: Double = uniqueHosts.count > 1024 ? 0.012 : 0.035
        var index = 0
        while index < uniqueHosts.count {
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
        let allowResend = uniqueHosts.count <= 1024
        var buffer = [UInt8](repeating: 0, count: 2048)

        while true {
            let now = monotonicNow()
            if now >= deadline { break }

            if allowResend, !resent, now >= resendAt {
                resent = true
                // Retry hosts that have not answered yet (UDP-like ICMP can drop under load).
                var unanswered = Set<UInt32>()
                for item in pending.values where results[item.host] == nil {
                    unanswered.insert(item.host)
                }
                for host in unanswered {
                    transmit(to: host, now: now)
                }
            }

            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let waitMilliseconds = Int32(max(1, min(20, (deadline - now) * 1000)))
            let polled = poll(&descriptor, 1, waitMilliseconds)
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
                let bytes = Array(buffer[0..<count])
                var offset = 0
                if bytes.count >= 20, (bytes[0] >> 4) == 4 {
                    offset = Int(bytes[0] & 0x0F) * 4
                }
                guard bytes.count >= offset + 8 else { continue }
                guard bytes[offset] == 0 else { continue } // echo reply only
                let replySequence = (UInt16(bytes[offset + 6]) << 8) | UInt16(bytes[offset + 7])
                guard let item = pending[replySequence], item.host == sourceIP else { continue }
                if results[sourceIP] == nil {
                    results[sourceIP] = max(0, (monotonicNow() - item.sentAt) * 1000)
                }
            }
        }
        return results
    }
}
