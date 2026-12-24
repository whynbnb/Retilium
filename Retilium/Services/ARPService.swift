import Foundation
import Darwin

struct ARPEntry: Hashable, Sendable {
    let ip: String
    let mac: String
    let interfaceName: String?
}

/// Reads the kernel ARP/neighbour table and actively primes it with UDP datagrams so that
/// hosts which ignore ICMP and have no open discovery ports can still be discovered at layer 2.
enum ARPService {
    // MARK: Reading the kernel table

    static func readTable() -> [ARPEntry] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            return []
        }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0, length > 0 else {
            return []
        }

        var entries: [ARPEntry] = []
        buffer.withUnsafeBytes { raw in
            var offset = 0
            let headerSize = MemoryLayout<rt_msghdr2>.size
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr2.self)
                let messageLength = Int(header.rtm_msglen)
                guard messageLength > 0, offset + messageLength <= length else { break }

                var ipValue: UInt32?
                var mac: String?
                var interfaceName: String?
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

                    if flag == RTA_DST, family == AF_INET, saLength >= MemoryLayout<sockaddr_in>.size {
                        let sin = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in.self)
                        ipValue = UInt32(bigEndian: sin.pointee.sin_addr.s_addr)
                    } else if flag == RTA_GATEWAY, family == AF_LINK, saLength >= MemoryLayout<sockaddr_dl>.size {
                        let sdl = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_dl.self)
                        let nameLength = Int(sdl.pointee.sdl_nlen)
                        let addressLength = Int(sdl.pointee.sdl_alen)
                        let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data) ?? 8
                        let base = UnsafeRawPointer(sdl).advanced(by: dataOffset)
                        if nameLength > 0, nameLength <= 32 {
                            let nameBytes = UnsafeRawBufferPointer(start: base, count: nameLength)
                            interfaceName = String(decoding: nameBytes, as: UTF8.self)
                        }
                        if addressLength == 6 {
                            let macBytes = UnsafeRawBufferPointer(start: base.advanced(by: nameLength), count: 6)
                            let formatted = macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
                            if isValidUnicastMAC(formatted) { mac = formatted }
                        }
                    }
                    addressOffset += (saLength + 3) & ~3
                }

                if let ipValue, let mac {
                    entries.append(ARPEntry(ip: IPv4.string(ipValue), mac: mac, interfaceName: interfaceName))
                }
                offset += messageLength
            }
        }
        return entries
    }

    /// Fallback/auxiliary lookup through `/usr/sbin/arp -an`; supports both the classic
    /// `? (ip) at mac on en0` layout and the tabular layout used by newer macOS releases.
    static func readViaCommand() async -> [ARPEntry] {
        guard let output = try? await ProcessRunner.run(executable: "/usr/sbin/arp", arguments: ["-an"], timeout: 3).stdout else {
            return []
        }
        return parseARPOutput(output)
    }

    static func allEntries() async -> [ARPEntry] {
        var entries = readTable()
        if entries.isEmpty {
            entries = await readViaCommand()
        }
        return entries
    }

    /// Waits briefly for ARP resolutions triggered by priming to settle, then returns the table.
    /// It exits early when the table stays empty (neighbour table unavailable / virtualized
    /// network) and falls back to one `arp -an` read, or once the entry count has been stable for
    /// a short quiet window so late responders are included.
    static func settledEntries(maxWait: TimeInterval) async -> [ARPEntry] {
        let kernelEntries: [ARPEntry] = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let start = Date()
                let deadline = start.addingTimeInterval(max(0.02, maxWait))
                let emptyCutoff = start.addingTimeInterval(min(0.12, maxWait))
                var entries = readTable()
                var lastCount = entries.count
                var lastChange = start
                while Date() < deadline {
                    if entries.isEmpty {
                        if Date() >= emptyCutoff { break }
                    } else if Date().timeIntervalSince(lastChange) >= 0.06 {
                        break
                    }
                    usleep(20_000)
                    let current = readTable()
                    if current.count != lastCount {
                        lastCount = current.count
                        lastChange = Date()
                    }
                    entries = current
                }
                continuation.resume(returning: entries)
            }
        }
        if !kernelEntries.isEmpty { return kernelEntries }
        return await readViaCommand()
    }

    /// Combines ARP snapshots, preferring the newer entry when an IP appears in both.
    static func mergeEntries(_ initial: [ARPEntry], _ latest: [ARPEntry]) -> [ARPEntry] {
        var byKey: [String: ARPEntry] = [:]
        for entry in initial {
            byKey["\(entry.ip)|\(entry.interfaceName ?? "")"] = entry
        }
        for entry in latest {
            byKey["\(entry.ip)|\(entry.interfaceName ?? "")"] = entry
        }
        return Array(byKey.values)
    }

    static func parseARPOutput(_ output: String) -> [ARPEntry] {
        var results: [ARPEntry] = []
        let classic = try? NSRegularExpression(
            pattern: #"^[^\s]*\s+\(([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\)\s+at\s+([0-9a-fA-F:]+)\s+on\s+(\S+)"#,
            options: []
        )
        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if let classic {
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                if let match = classic.firstMatch(in: line, options: [], range: range),
                   let ipRange = Range(match.range(at: 1), in: line),
                   let macRange = Range(match.range(at: 2), in: line),
                   let ifRange = Range(match.range(at: 3), in: line) {
                    let mac = normalizeMAC(String(line[macRange]))
                    if let mac, IPv4.parse(String(line[ipRange])) != nil {
                        results.append(ARPEntry(ip: String(line[ipRange]), mac: mac, interfaceName: String(line[ifRange])))
                    }
                    continue
                }
            }
            // Tabular layout: "<ip> <mac> <expire...> <netif> ..."
            let columns = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard columns.count >= 3, IPv4.parse(columns[0]) != nil, let mac = normalizeMAC(columns[1]) else { continue }
            let iface = columns.first(where: { column in
                column.hasPrefix("en") || column.hasPrefix("bridge") || column.hasPrefix("utun") || column.hasPrefix("ppp")
            })
            results.append(ARPEntry(ip: columns[0], mac: mac, interfaceName: iface))
        }
        return results
    }

    static func normalizeMAC(_ raw: String) -> String? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var octets: [String] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 2, part.allSatisfy({ $0.isHexDigit }) else { return nil }
            octets.append(String(format: "%02X", Int(part, radix: 16) ?? 0))
        }
        let mac = octets.joined(separator: ":")
        return isValidUnicastMAC(mac) ? mac : nil
    }

    static func isValidUnicastMAC(_ mac: String) -> Bool {
        let hex = mac.filter { $0.isHexDigit }
        guard hex.count == 12, hex != "000000000000" else { return false }
        // Multicast/broadcast bit is the least significant bit of the first octet.
        let first = Int(hex.prefix(2), radix: 16) ?? 0
        return (first & 0x01) == 0
    }

    // MARK: Active priming

    /// Sends a tiny UDP datagram to each host. No service needs to listen: transmitting forces the
    /// kernel to resolve the destination's link-layer address, populating the ARP table.
    static func prime(hosts: [UInt32], interfaceIndex: UInt32?, port: UInt16 = 9) {
        guard !hosts.isEmpty else { return }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        defer { close(fd) }
        if let interfaceIndex, interfaceIndex > 0 {
            var index = interfaceIndex
            _ = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size))
        }
        let payload: [UInt8] = [0x52, 0x54] // "RT"
        for host in hosts {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr = in_addr(s_addr: host.bigEndian)
            _ = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(fd, payload, payload.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }
}
