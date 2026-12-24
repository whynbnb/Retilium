import Foundation
import Darwin

/// SMB / NetBIOS identity learned from a UDP/137 NBSTAT (node status) query.
struct NetBIOSInfo: Hashable, Sendable {
    /// SMB / computer name (NetBIOS suffix 0x20 server service or 0x00 workstation).
    let name: String?
    /// Workgroup or domain name (NetBIOS suffix 0x1E / 0x00 group / 0x1B / 0x1C).
    let domain: String?
}

/// Queries the classic NetBIOS node status service (NBSTAT) for SMB names and workgroups.
/// Windows PCs, Samba/NAS shares and macOS file sharing answer this single UDP datagram;
/// hosts that do not run NetBIOS are skipped after a short per-host timeout.
enum NetBIOSService {
    /// Queries every host concurrently from a single UDP socket: one NBSTAT datagram is sent to
    /// each address, then replies are collected in a poll loop until all hosts answered or the
    /// deadline expires. This avoids thread-per-host blocking and covers large host lists within
    /// a single timeout window instead of starving hosts behind slow worker slots.
    static func scan(hosts: [String], timeout: TimeInterval = 0.7) async -> [String: NetBIOSInfo] {
        let unique = Set(hosts).sorted()
        guard !unique.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: scanSync(hosts: unique, timeout: timeout))
            }
        }
    }

    // MARK: Packet encoding / decoding (pure, unit-tested)

    /// Builds a NetBIOS node status request for the wildcard name "*".
    static func makeQuery(transactionID: UInt16) -> Data {
        var data = Data()
        data.append(UInt8(transactionID >> 8))
        data.append(UInt8(transactionID & 0xFF))
        data.append(contentsOf: [0x00, 0x00]) // standard query
        data.append(contentsOf: [0x00, 0x01]) // QDCOUNT = 1
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) // AN / NS / AR counts
        // First-level encoded "*": 0x20 + "CK" + 30 × "A" + 0x00
        data.append(0x20)
        data.append(contentsOf: Array("CK".utf8))
        data.append(Data(repeating: 0x41, count: 30))
        data.append(0x00)
        data.append(contentsOf: [0x00, 0x21]) // NBSTAT
        data.append(contentsOf: [0x00, 0x01]) // IN
        return data
    }

    /// Parses an NBSTAT response and extracts the SMB computer name and workgroup/domain.
    static func parseResponse(_ data: Data, transactionID: UInt16? = nil) -> NetBIOSInfo? {
        guard data.count >= 12 else { return nil }
        if let transactionID, readUInt16(data, 0) != transactionID { return nil }
        let flags = readUInt16(data, 2) ?? 0
        guard flags & 0x8000 != 0 else { return nil } // must be a response
        guard let questionCount = readUInt16(data, 4), let answerCount = readUInt16(data, 6) else { return nil }

        var offset = 12
        for _ in 0..<Int(questionCount) {
            guard let next = skipName(data, from: offset), next + 4 <= data.count else { return nil }
            offset = next + 4
        }
        for _ in 0..<Int(answerCount) {
            guard let next = skipName(data, from: offset) else { return nil }
            offset = next
            guard offset + 10 <= data.count,
                  let type = readUInt16(data, offset),
                  let rdLength = readUInt16(data, offset + 8) else { return nil }
            offset += 10
            let length = Int(rdLength)
            guard offset + length <= data.count else { return nil }
            if type == 0x0021, let info = parseNBSTAT(data, rdataStart: offset, length: length) {
                return info
            }
            offset += length
        }
        return nil
    }

    private static func parseNBSTAT(_ data: Data, rdataStart: Int, length: Int) -> NetBIOSInfo? {
        guard length >= 1 else { return nil }
        let base = data.startIndex + rdataStart
        let count = Int(data[base])
        var serverName: String?
        var workstationName: String?
        var domain: String?

        for index in 0..<count {
            let start = 1 + index * 18
            guard start + 18 <= length else { break }
            let nameSlice = data[(base + start)..<(base + start + 15)]
            let raw = String(decoding: nameSlice, as: UTF8.self)
            let name = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \0"))
            let suffix = data[base + start + 15]
            let groupFlags = (UInt16(data[base + start + 16]) << 8) | UInt16(data[base + start + 17])
            let isGroup = (groupFlags & 0x8000) != 0

            guard !name.isEmpty, name != "*", !name.hasPrefix("CKAAAA") else { continue }
            guard !name.hasPrefix("\u{01}\u{02}") else { continue }
            guard !name.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value > 0x7E }) else { continue }

            if !isGroup {
                if suffix == 0x20 {
                    if serverName == nil { serverName = name }
                } else if suffix == 0x00, workstationName == nil {
                    workstationName = name
                }
            } else {
                if suffix == 0x1E, domain == nil {
                    domain = name
                } else if suffix == 0x00, domain == nil {
                    domain = name
                } else if (suffix == 0x1B || suffix == 0x1C), domain == nil {
                    domain = name
                }
            }
        }

        let name = serverName ?? workstationName
        guard name != nil || domain != nil else { return nil }
        return NetBIOSInfo(name: name, domain: domain)
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        let start = data.startIndex + offset
        return (UInt16(data[start]) << 8) | UInt16(data[start + 1])
    }

    private static func skipName(_ data: Data, from offset: Int) -> Int? {
        var index = offset
        while index < data.count {
            let length = Int(data[data.startIndex + index])
            if length == 0 { return index + 1 }
            if length & 0xC0 == 0xC0 { return index + 2 }
            index += 1 + length
        }
        return nil
    }

    // MARK: Blocking UDP query

    private static func monotonicNow() -> Double {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000.0
    }

    private static func scanSync(hosts: [String], timeout: TimeInterval) -> [String: NetBIOSInfo] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [:] }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)

        let transactionID = UInt16.random(in: 1...UInt16.max)
        let query = [UInt8](makeQuery(transactionID: transactionID))
        var pending = Set<UInt32>()
        var results: [String: NetBIOSInfo] = [:]

        for ip in hosts {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(137).bigEndian
            guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { continue }
            let hostValue = UInt32(bigEndian: address.sin_addr.s_addr)
            let sent = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(fd, query, query.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if sent > 0 { pending.insert(hostValue) }
        }
        guard !pending.isEmpty else { return [:] }

        let deadline = monotonicNow() + max(0.05, timeout)
        var buffer = [UInt8](repeating: 0, count: 1024)
        while !pending.isEmpty {
            let remaining = deadline - monotonicNow()
            if remaining <= 0 { break }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let polled = poll(&descriptor, 1, Int32(max(1, min(remaining * 1000, 250))))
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
                if count <= 0 {
                    if count < 0 {
                        let code = errno
                        if code != EAGAIN, code != EWOULDBLOCK, code != EINTR,
                           code != ECONNREFUSED, code != EHOSTUNREACH, code != ENETUNREACH {
                            return results
                        }
                    }
                    break
                }
                let sourceIP = UInt32(bigEndian: source.sin_addr.s_addr)
                guard pending.contains(sourceIP) else { continue }
                let data = Data(buffer[0..<count])
                guard let info = parseResponse(data, transactionID: transactionID),
                      info.name != nil || info.domain != nil else { continue }
                results[IPv4.string(sourceIP)] = info
                pending.remove(sourceIP)
                if pending.isEmpty { break }
            }
        }
        return results
    }
}
