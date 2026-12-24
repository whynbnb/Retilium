import Foundation
import Darwin

struct IPv6Neighbor: Hashable, Sendable {
    let address: String
    let mac: String?
    let interfaceName: String?
}

/// IPv6 address discovery for LAN hosts.
///
/// Link-local addresses are discovered with unprivileged ICMPv6 echo requests
/// (`SOCK_DGRAM` + `IPPROTO_ICMPV6`) sent to the all-nodes multicast address `ff02::1` and to the
/// EUI-64 link-local address derived from each known MAC, then completed with the kernel NDP
/// neighbour cache. Global / ULA addresses come from the neighbour cache and from AAAA answers
/// resolved through the system resolver (mDNS `.local` names and DNS PTR names).
enum IPv6Discovery {
    // MARK: Formatting & classification

    /// Canonical lowercase compressed form of an IPv6 literal, or nil when invalid.
    static func canonical(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var address = in6_addr()
        guard inet_pton(AF_INET6, trimmed, &address) == 1 else { return nil }
        return format(&address)
    }

    private static func format(_ address: inout in6_addr) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &address, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
        return String(cBuffer: buffer).lowercased()
    }

    private static func addressBytes(_ raw: String) -> [UInt8]? {
        var address = in6_addr()
        guard inet_pton(AF_INET6, raw.trimmingCharacters(in: .whitespacesAndNewlines), &address) == 1 else { return nil }
        var copy = address
        let bytes = withUnsafeBytes(of: &copy) { Array($0) }
        return bytes.count == 16 ? bytes : nil
    }

    static func isLinkLocal(_ raw: String) -> Bool {
        guard let bytes = addressBytes(raw) else { return false }
        return bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80
    }

    /// Unique-local address (fc00::/7).
    static func isUniqueLocal(_ raw: String) -> Bool {
        guard let bytes = addressBytes(raw) else { return false }
        return (bytes[0] & 0xFE) == 0xFC
    }

    /// Global unicast or unique-local address: not link-local, multicast, loopback or unspecified.
    static func isGlobalUnicast(_ raw: String) -> Bool {
        guard let bytes = addressBytes(raw) else { return false }
        if bytes[0] == 0xFF { return false }
        if bytes.allSatisfy({ $0 == 0 }) { return false }
        if bytes[0..<15].allSatisfy({ $0 == 0 }), bytes[15] == 1 { return false }
        if bytes[0] == 0xFE, (bytes[1] & 0xC0) == 0x80 { return false }
        if bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xFF, bytes[11] == 0xFF { return false } // IPv4-mapped
        return true
    }

    /// EUI-64 link-local address derived from a 48-bit MAC
    /// (e.g. `50:4F:3B:13:EE:18` -> `fe80::524f:3bff:fe13:ee18`).
    static func eui64LinkLocal(forMAC mac: String) -> String? {
        let hex = mac.filter { $0.isHexDigit }
        guard hex.count == 12 else { return nil }
        var octets: [UInt8] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            guard let value = UInt8(hex[index..<next], radix: 16) else { return nil }
            octets.append(value)
            index = next
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes[0] = 0xFE
        bytes[1] = 0x80
        bytes[8] = octets[0] ^ 0x02
        bytes[9] = octets[1]
        bytes[10] = octets[2]
        bytes[11] = 0xFF
        bytes[12] = 0xFE
        bytes[13] = octets[3]
        bytes[14] = octets[4]
        bytes[15] = octets[5]
        var address = in6_addr()
        withUnsafeMutableBytes(of: &address) { destination in
            destination.copyBytes(from: bytes)
        }
        return format(&address)
    }

    // MARK: Active ICMPv6 probe

    /// Sends ICMPv6 echo requests to `ff02::1` and to the EUI-64 link-local address of each known
    /// MAC on the interface, and returns the distinct source addresses of all echo replies.
    static func probeLinkLocal(interfaceIndex: UInt32, macs: [String], timeout: TimeInterval = 0.5) async -> Set<String> {
        guard interfaceIndex > 0 else { return [] }
        let targets = Array(Set(macs.compactMap { eui64LinkLocal(forMAC: $0) })).sorted()
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: probeSync(interfaceIndex: interfaceIndex, extraTargets: targets, timeout: timeout))
            }
        }
    }

    private static func monotonicNow() -> Double {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000.0
    }

    private static func probeSync(interfaceIndex: UInt32, extraTargets: [String], timeout: TimeInterval) -> Set<String> {
        let fd = socket(AF_INET6, SOCK_DGRAM, IPPROTO_ICMPV6)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        var receiveBuffer: Int32 = 1 << 20
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &receiveBuffer, socklen_t(MemoryLayout<Int32>.size))

        var targets = ["ff02::1"]
        for target in extraTargets where !targets.contains(target) {
            targets.append(target)
        }
        let targetSet = Set(targets)

        func makeEchoRequest(sequence: UInt16) -> [UInt8] {
            var packet = [UInt8](repeating: 0, count: 16)
            packet[0] = 128 // ICMPv6 echo request
            packet[4] = 0x52
            packet[5] = 0x54
            packet[6] = UInt8(sequence >> 8)
            packet[7] = UInt8(sequence & 0xFF)
            return packet
        }

        func send(_ packet: [UInt8], to target: String) {
            var destination = sockaddr_in6()
            destination.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            destination.sin6_family = sa_family_t(AF_INET6)
            destination.sin6_scope_id = interfaceIndex
            guard inet_pton(AF_INET6, target, &destination.sin6_addr) == 1 else { return }
            _ = withUnsafePointer(to: &destination) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(fd, packet, packet.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        }

        func transmitAll(sequence: UInt16) {
            let packet = makeEchoRequest(sequence: sequence)
            for target in targets { send(packet, to: target) }
        }

        let start = monotonicNow()
        let deadline = start + max(0.1, timeout)
        let resendAt = start + max(0.05, timeout) * 0.45
        let unicastPacket = makeEchoRequest(sequence: 3)
        var unicastProbed = Set<String>()
        let maxUnicastProbes = 128
        transmitAll(sequence: 1)
        var resent = false
        var results = Set<String>()
        var buffer = [UInt8](repeating: 0, count: 2048)

        while true {
            let now = monotonicNow()
            if now >= deadline { break }
            if !resent, now >= resendAt {
                resent = true
                transmitAll(sequence: 2)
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
                var source = sockaddr_in6()
                var sourceLength = socklen_t(MemoryLayout<sockaddr_in6>.size)
                let count = withUnsafeMutablePointer(to: &source) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                        recvfrom(fd, &buffer, buffer.count, 0, sockaddrPointer, &sourceLength)
                    }
                }
                if count <= 0 {
                    if count < 0, errno != EAGAIN, errno != EWOULDBLOCK, errno != EINTR { return results }
                    break
                }
                let isEchoReply = buffer.withUnsafeBufferPointer { pointer -> Bool in
                    guard pointer.count >= 8, let base = pointer.baseAddress else { return false }
                    var offset = 0
                    if count >= 40, (base[0] >> 4) == 6 { offset = 40 }
                    return count >= offset + 8 && base[offset] == 129
                }
                guard isEchoReply else { continue }
                var address = source.sin6_addr
                guard let formatted = format(&address) else { continue }
                if results.insert(formatted).inserted,
                   !targetSet.contains(formatted), isLinkLocal(formatted),
                   unicastProbed.count < maxUnicastProbes {
                    // Sending a unicast echo forces the kernel to resolve the peer's link-layer
                    // address, so privacy / random link-local addresses also land in the NDP cache
                    // and can be matched back to a device by MAC.
                    unicastProbed.insert(formatted)
                    send(unicastPacket, to: formatted)
                }
            }
        }
        return results
    }
    // MARK: Kernel NDP neighbour cache

    /// Reads the IPv6 neighbour cache from the kernel routing table (`NET_RT_FLAGS` + `RTF_LLINFO`).
    static func readNeighborTable() async -> [IPv6Neighbor] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: readNeighborTableSync())
            }
        }
    }

    private static func readNeighborTableSync() -> [IPv6Neighbor] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET6, NET_RT_FLAGS, RTF_LLINFO]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0, length > 0 else { return [] }

        var results: [IPv6Neighbor] = []
        buffer.withUnsafeBytes { raw in
            var offset = 0
            let headerSize = MemoryLayout<rt_msghdr>.size
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
                let messageLength = Int(header.rtm_msglen)
                guard messageLength > 0, offset + messageLength <= length else { break }
                let nextOffset = offset + messageLength
                defer { offset = nextOffset }
                guard Int(header.rtm_flags) & Int(RTF_LLINFO) != 0 else { continue }

                var address: String?
                var mac: String?
                var interfaceIndex = UInt32(header.rtm_index)
                var addressOffset = offset + headerSize
                let messageEnd = offset + messageLength

                for bit in 0..<8 {
                    let flag = 1 << bit
                    guard Int(header.rtm_addrs) & flag != 0 else { continue }
                    guard addressOffset + MemoryLayout<sockaddr>.size <= messageEnd else { break }
                    let sa = raw.baseAddress!.advanced(by: addressOffset).assumingMemoryBound(to: sockaddr.self)
                    let saLength = Int(sa.pointee.sa_len)
                    guard saLength >= 2 else { break }
                    let family = Int32(sa.pointee.sa_family)

                    if flag == RTA_DST, family == AF_INET6, saLength >= MemoryLayout<sockaddr_in6>.size {
                        let sin6 = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in6.self)
                        var addr = sin6.pointee.sin6_addr
                        var bytes = withUnsafeBytes(of: &addr) { Array($0) }
                        if bytes.count == 16 {
                            // KAME-based stacks embed the interface scope id in the second 16-bit word
                            // of link-local addresses stored in the routing table.
                            if bytes[0] == 0xFE, (bytes[1] & 0xC0) == 0x80 {
                                let scope = (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                                if scope > 0 { interfaceIndex = scope }
                                bytes[2] = 0
                                bytes[3] = 0
                            }
                            var normalized = in6_addr()
                            withUnsafeMutableBytes(of: &normalized) { destination in
                                destination.copyBytes(from: bytes)
                            }
                            address = format(&normalized)
                        }
                    } else if flag == RTA_GATEWAY, family == AF_LINK, saLength >= MemoryLayout<sockaddr_dl>.size {
                        let sdl = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_dl.self)
                        let nameLength = Int(sdl.pointee.sdl_nlen)
                        let addressLength = Int(sdl.pointee.sdl_alen)
                        let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data) ?? 8
                        let base = UnsafeRawPointer(sdl).advanced(by: dataOffset)
                        if addressLength == 6 {
                            let macBytes = UnsafeRawBufferPointer(start: base.advanced(by: nameLength), count: 6)
                            let formatted = macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
                            if ARPService.isValidUnicastMAC(formatted), formatted != "02:00:00:00:00:00" {
                                mac = formatted
                            }
                        }
                    }
                    addressOffset += (saLength + 3) & ~3
                }

                if let address, let mac {
                    var interfaceName: String?
                    if interfaceIndex > 0 {
                        var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                        if if_indextoname(interfaceIndex, &nameBuffer) != nil {
                            interfaceName = String(cBuffer: nameBuffer)
                        }
                    }
                    results.append(IPv6Neighbor(address: address, mac: mac, interfaceName: interfaceName))
                }
            }
        }
        return results
    }

    // MARK: Hostname AAAA resolution

    /// Resolves IPv6 addresses for hostnames through the system resolver (mDNS `.local` names and
    /// unicast DNS names), concurrently and bounded by `timeout`.
    static func resolveNames(_ names: [String], interfaceIndex: UInt32 = 0, timeout: TimeInterval = 0.8) async -> [String: [String]] {
        let cleaned = Set(names.compactMap { raw -> String? in
            var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while name.hasSuffix(".") { name.removeLast() }
            guard !name.isEmpty, IPv4.parse(name) == nil, !name.contains(":") else { return nil }
            return name.lowercased()
        })
        guard !cleaned.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let state = NameState(names: cleaned.sorted())
                let group = DispatchGroup()
                let queue = DispatchQueue(
                    label: "me.whynbnb.retilium.ipv6names",
                    qos: .userInitiated,
                    attributes: .concurrent
                )
                for _ in 0..<min(16, cleaned.count) {
                    group.enter()
                    queue.async {
                        while let name = state.nextName() {
                            let addresses = resolveSync(name: name, interfaceIndex: interfaceIndex)
                            if !addresses.isEmpty {
                                state.record(addresses, for: name)
                            }
                        }
                        group.leave()
                    }
                }
                _ = group.wait(timeout: .now() + max(0.05, timeout))
                state.stop()
                continuation.resume(returning: state.snapshot())
            }
        }
    }

    private static func resolveSync(name: String, interfaceIndex: UInt32) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_INET6
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &result) == 0, let first = result else { return [] }
        defer { freeaddrinfo(first) }
        var addresses: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            defer { cursor = info.pointee.ai_next }
            guard let sa = info.pointee.ai_addr, Int32(sa.pointee.sa_family) == AF_INET6 else { continue }
            let sin6 = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in6.self)
            var addr = sin6.pointee.sin6_addr
            guard let formatted = format(&addr) else { continue }
            if isLinkLocal(formatted) {
                // Keep link-local AAAA answers that belong to the scanned interface (or are unscoped);
                // drop loopback / tunnel / other-interface results that macOS also returns.
                let scope = sin6.pointee.sin6_scope_id
                guard scope == 0 || scope == interfaceIndex else { continue }
            } else if !isGlobalUnicast(formatted) {
                continue
            }
            guard !addresses.contains(formatted) else { continue }
            addresses.append(formatted)
        }
        return addresses
    }

    // MARK: Attribution

    /// Maps IPv6 addresses onto discovered devices by MAC (EUI-64 echo replies and NDP neighbour
    /// cache entries) and by AAAA answers for the devices' mDNS / DNS hostnames.
    static func attribute(
        devices: [DiscoveredDevice],
        linkLocalReplies: Set<String>,
        neighbors: [IPv6Neighbor],
        namedAddresses: [String: [String]],
        interfaceName: String
    ) -> [String: [String]] {
        var macToIP: [String: String] = [:]
        var eui64ToIP: [String: String] = [:]
        for device in devices {
            guard let mac = device.macAddress else { continue }
            let normalized = mac.uppercased()
            if macToIP[normalized] == nil { macToIP[normalized] = device.ip }
            if let eui = eui64LinkLocal(forMAC: normalized), eui64ToIP[eui] == nil {
                eui64ToIP[eui] = device.ip
            }
        }

        var assigned: [String: Set<String>] = [:]
        func add(_ ip: String, _ rawAddress: String) {
            guard let address = canonical(rawAddress) else { return }
            guard isLinkLocal(address) || isGlobalUnicast(address) else { return }
            assigned[ip, default: []].insert(address)
        }

        var neighborByAddress: [String: IPv6Neighbor] = [:]
        for neighbor in neighbors {
            guard let address = canonical(neighbor.address) else { continue }
            if neighborByAddress[address] == nil { neighborByAddress[address] = neighbor }
        }

        // 1. ICMPv6 echo replies: EUI-64 derived MAC first, then the NDP cache.
        for rawReply in linkLocalReplies {
            guard let reply = canonical(rawReply) else { continue }
            if let ip = eui64ToIP[reply] {
                add(ip, reply)
            } else if let mac = neighborByAddress[reply]?.mac?.uppercased(), let ip = macToIP[mac] {
                add(ip, reply)
            }
        }

        // 2. NDP neighbour cache entries on the scanned interface, matched by MAC.
        for neighbor in neighbors {
            if let iface = neighbor.interfaceName, iface != interfaceName { continue }
            guard let address = canonical(neighbor.address), let mac = neighbor.mac?.uppercased(), let ip = macToIP[mac] else { continue }
            add(ip, address)
        }

        // 3. Hostname AAAA answers (mDNS `.local` names and reverse DNS names).
        for device in devices {
            var candidates: [String] = []
            for raw in [device.mdnsName, device.hostname, device.dnsName] {
                guard let raw else { continue }
                var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                while name.hasSuffix(".") { name.removeLast() }
                let lowered = name.lowercased()
                if !lowered.isEmpty, !candidates.contains(lowered) { candidates.append(lowered) }
            }
            for name in candidates {
                for address in namedAddresses[name] ?? [] {
                    // Local entries on another interface should not inherit this interface's link-local address.
                    if device.isLocal, let localInterface = device.localInterfaceName,
                       localInterface != interfaceName, isLinkLocal(address) {
                        continue
                    }
                    add(device.ip, address)
                }
            }
        }

        return assigned.mapValues { $0.sorted() }
    }
}

private final class NameState: @unchecked Sendable {
    private let lock = NSLock()
    private let names: [String]
    private var nextIndex = 0
    private var stopped = false
    private var results: [String: [String]] = [:]

    init(names: [String]) {
        self.names = names
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    func nextName() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped, nextIndex < names.count else { return nil }
        let name = names[nextIndex]
        nextIndex += 1
        return name
    }

    func record(_ addresses: [String], for name: String) {
        lock.lock()
        results[name] = addresses
        lock.unlock()
    }

    func snapshot() -> [String: [String]] {
        lock.lock()
        defer { lock.unlock() }
        return results
    }
}
