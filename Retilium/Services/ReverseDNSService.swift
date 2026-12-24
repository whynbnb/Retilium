import Foundation
import Darwin

/// Resolves PTR (reverse DNS) hostnames for discovered IPv4 addresses.
///
/// Most home routers publish DHCP client names through PTR records (for example
/// `oneplus-pad-pro`, `nx712j`, `ipad` or `desktop-ai040fc`), so devices that do not
/// advertise Bonjour records still get a recognisable name on cards, in search, in
/// reports and in the details sidebar. Lookups go through the system resolver
/// (mDNSResponder) with several bounded worker threads and a hard deadline; blocking
/// `getnameinfo` calls run off the cooperative thread pool and never stall a scan.
enum ReverseDNS {
    /// Looks up PTR hostnames for the given IPv4 addresses.
    /// Addresses without a usable PTR record are omitted from the result.
    static func lookup(hosts: [String], timeout: TimeInterval = 1.2) async -> [String: String] {
        let unique = Set(hosts).sorted()
        guard !unique.isEmpty else { return [:] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let state = LookupState(hosts: unique)
                let group = DispatchGroup()
                let queue = DispatchQueue(
                    label: "me.whynbnb.retilium.reversedns",
                    qos: .userInitiated,
                    attributes: .concurrent
                )
                let workerCount = min(32, unique.count)
                for _ in 0..<workerCount {
                    group.enter()
                    queue.async {
                        while let ip = state.nextHost() {
                            if let name = resolveSync(ip: ip) {
                                state.record(name, for: ip)
                            }
                        }
                        group.leave()
                    }
                }
                _ = group.wait(timeout: .now() + max(0.05, timeout))
                // In-flight getnameinfo calls cannot be cancelled, but stop workers from picking
                // up additional hosts after the deadline so nothing lingers into the next scan.
                state.stop()
                continuation.resume(returning: state.snapshot())
            }
        }
    }

    /// Normalizes a raw PTR answer and rejects placeholder answers (the IP itself,
    /// `localhost`, reverse-zone names or anything containing whitespace).
    static func parseHostname(_ raw: String, ip: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty else { return nil }
        guard name.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        // Routers commonly answer with the queried address when a lease has no hostname.
        guard IPv4.parse(name) == nil else { return nil }
        let lower = name.lowercased()
        guard lower != "localhost", !lower.hasSuffix(".in-addr.arpa"), !lower.hasSuffix(".ip6.arpa") else {
            return nil
        }
        return name
    }

    private static func resolveSync(ip: String) -> String? {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getnameinfo(
                    sockaddrPointer,
                    socklen_t(MemoryLayout<sockaddr_in>.size),
                    &buffer,
                    socklen_t(buffer.count),
                    nil,
                    0,
                    NI_NAMEREQD
                )
            }
        }
        guard status == 0 else { return nil }
        return parseHostname(String(cBuffer: buffer), ip: ip)
    }
}

private final class LookupState: @unchecked Sendable {
    private let lock = NSLock()
    private let hosts: [String]
    private var nextIndex = 0
    private var stopped = false
    private var results: [String: String] = [:]

    init(hosts: [String]) {
        self.hosts = hosts
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    func nextHost() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped, nextIndex < hosts.count else { return nil }
        let host = hosts[nextIndex]
        nextIndex += 1
        return host
    }

    func record(_ name: String, for ip: String) {
        lock.lock()
        results[ip] = name
        lock.unlock()
    }

    func snapshot() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return results
    }
}
