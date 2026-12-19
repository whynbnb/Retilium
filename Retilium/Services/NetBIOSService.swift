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
    /// Runs NBSTAT queries concurrently for the given IPv4 hosts, bounded by `timeout`.
    static func scan(hosts: [String], timeout: TimeInterval = 0.7) async -> [String: NetBIOSInfo] {
        let unique = Set(hosts).sorted()
        guard !unique.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let state = QueryState(hosts: unique)
                let group = DispatchGroup()
                let queue = DispatchQueue(
                    label: "me.whynbnb.retilium.netbios",
                    qos: .userInitiated,
                    attributes: .concurrent
                )
                let workerCount = min(24, unique.count)
                for _ in 0..<workerCount {
                    group.enter()
                    queue.async {
                        while let ip = state.nextHost() {
                            if let info = querySync(ip: ip, timeout: timeout) {
                                state.record(info, for: ip)
                            }
                        }
                        group.leave()
                    }
                }
                _ = group.wait(timeout: .now() + max(0.1, timeout + 0.15))
                continuation.resume(returning: state.snapshot())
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

    private static func querySync(ip: String, timeout: TimeInterval) -> NetBIOSInfo? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(137).bigEndian
        guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return nil }

        let transactionID = UInt16.random(in: 1...UInt16.max)
        let query = [UInt8](makeQuery(transactionID: transactionID))
        let sent = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                sendto(fd, query, query.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent > 0 else { return nil }

        let deadline = monotonicNow() + max(0.05, timeout)
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let remaining = deadline - monotonicNow()
            if remaining <= 0 { break }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let polled = poll(&descriptor, 1, Int32(max(1, min(remaining * 1000, 250))))
            if polled < 0 {
                if errno == EINTR { continue }
                break
            }
            if polled == 0 { continue }

            var source = sockaddr_in()
            var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &source) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    recvfrom(fd, &buffer, buffer.count, 0, sockaddrPointer, &sourceLength)
                }
            }
            guard count > 0 else { continue }
            let data = Data(buffer[0..<count])
            if let info = parseResponse(data, transactionID: transactionID), info.name != nil || info.domain != nil {
                return info
            }
        }
        return nil
    }
}

private final class QueryState: @unchecked Sendable {
    private let lock = NSLock()
    private let hosts: [String]
    private var nextIndex = 0
    private var results: [String: NetBIOSInfo] = [:]

    init(hosts: [String]) {
        self.hosts = hosts
    }

    func nextHost() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard nextIndex < hosts.count else { return nil }
        let host = hosts[nextIndex]
        nextIndex += 1
        return host
    }

    func record(_ info: NetBIOSInfo, for ip: String) {
        lock.lock()
        results[ip] = info
        lock.unlock()
    }

    func snapshot() -> [String: NetBIOSInfo] {
        lock.lock()
        defer { lock.unlock() }
        return results
    }
}
