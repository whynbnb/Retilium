import Foundation
import Network

/// Shared validation and parsers for the diagnostic tools.
enum NetworkToolsService {
    /// Trims and validates a hostname or IP address suitable as a command argument.
    /// Rejects empty input, whitespace, option-looking values (`-…`) and `@…` (dig server syntax).
    static func sanitizeHost(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 253 else { return nil }
        guard !trimmed.hasPrefix("-"), !trimmed.hasPrefix("@") else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:_%")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return trimmed
    }

    /// Validates an optional custom DNS server (IP address or hostname).
    static func sanitizeServer(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 253, !trimmed.hasPrefix("-"), !trimmed.hasPrefix("@") else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return trimmed
    }
}

// MARK: - Ping

struct PingStatistics: Equatable, Sendable {
    let transmitted: Int
    let received: Int
    let packetLossPercent: Double
    let minMS: Double?
    let avgMS: Double?
    let maxMS: Double?
    let stddevMS: Double?
}

enum PingOutput {
    static func arguments(host: String, count: Int) -> [String] {
        let clamped = min(max(count, 1), 20)
        return ["-c", String(clamped), "-W", "1000", "-t", String(clamped + 4), host]
    }

    /// Parses the statistics block printed by macOS `/sbin/ping`.
    static func parse(_ output: String) -> PingStatistics? {
        guard let counts = firstMatch(
            #"(\d+) packets transmitted, (\d+) packets received(?:, \+\d+ duplicates)?, ([\d.]+)% packet loss"#,
            in: output
        ) else { return nil }
        guard let transmitted = Int(counts[1]),
              let received = Int(counts[2]),
              let loss = Double(counts[3]) else { return nil }
        let roundTrip = firstMatch(
            #"round-trip min/avg/max/stddev = ([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+) ms"#,
            in: output
        )
        return PingStatistics(
            transmitted: transmitted,
            received: received,
            packetLossPercent: loss,
            minMS: roundTrip.flatMap { Double($0[1]) },
            avgMS: roundTrip.flatMap { Double($0[2]) },
            maxMS: roundTrip.flatMap { Double($0[3]) },
            stddevMS: roundTrip.flatMap { Double($0[4]) }
        )
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        var groups: [String] = []
        for index in 0..<match.numberOfRanges {
            guard let groupRange = Range(match.range(at: index), in: text) else {
                groups.append("")
                continue
            }
            groups.append(String(text[groupRange]))
        }
        return groups
    }
}

// MARK: - Traceroute

enum TracerouteOutput {
    static func arguments(host: String, maxHops: Int = 16) -> [String] {
        let hops = min(max(maxHops, 1), 30)
        // -n: numeric only (skip reverse DNS), -q 1: one probe per hop, -w 1: one second wait.
        return ["-n", "-m", String(hops), "-q", "1", "-w", "1", host]
    }
}

// MARK: - DNS

enum DNSRecordType: String, CaseIterable, Identifiable, Sendable {
    case a = "A"
    case aaaa = "AAAA"
    case ptr = "PTR"
    case mx = "MX"
    case txt = "TXT"
    case cname = "CNAME"
    case ns = "NS"
    case srv = "SRV"
    case soa = "SOA"

    var id: String { rawValue }

    /// PTR queries against an IP address use `dig -x`.
    var usesReverseSyntax: Bool { self == .ptr }
}

enum DNSQuery {
    static func arguments(host rawHost: String, type: DNSRecordType, server rawServer: String) -> [String]? {
        guard let host = NetworkToolsService.sanitizeHost(rawHost) else { return nil }
        var args = ["+short", "+time=3", "+tries=1", "+nocmd", "+nostats"]
        let serverText = rawServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !serverText.isEmpty {
            guard let server = NetworkToolsService.sanitizeServer(serverText) else { return nil }
            args.append("@\(server)")
        }
        let isIPAddress = IPv4.parse(host) != nil || host.contains(":")
        if type.usesReverseSyntax, isIPAddress {
            args += ["-x", host]
        } else {
            args += [host, type.rawValue]
        }
        return args
    }

    static func parseAnswers(_ output: String) -> [String] {
        var seen = Set<String>()
        var answers: [String] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix(";") else { continue }
            if seen.insert(trimmed).inserted { answers.append(trimmed) }
        }
        return answers
    }
}

// MARK: - Remote TCP port probe

enum TCPProbeResult: Equatable, Sendable {
    case reachable(latencyMS: Double)
    case unreachable
}

private final class ProbeResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<TCPProbeResult, Never>?
    private var finished = false

    func install(_ continuation: CheckedContinuation<TCPProbeResult, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func finish(_ result: TCPProbeResult) {
        lock.lock()
        guard !finished, let continuation else {
            lock.unlock()
            return
        }
        finished = true
        self.continuation = nil
        lock.unlock()
        continuation.resume(returning: result)
    }
}

enum TCPPortProbe {
    /// Attempts a TCP connection to `host:port`, returning the handshake latency when reachable.
    /// Inputs must be validated by the caller (see `NetworkToolsService.sanitizeHost`).
    static func check(host: String, port: Int, timeout: TimeInterval = 3) async -> TCPProbeResult {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0 else {
            return .unreachable
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "me.whynbnb.retilium.portprobe")
        let gate = ProbeResumeGate()
        let started = Date()
        return await withCheckedContinuation { continuation in
            gate.install(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = max(0, Date().timeIntervalSince(started) * 1000)
                    gate.finish(.reachable(latencyMS: ms))
                    connection.cancel()
                case .failed, .waiting:
                    gate.finish(.unreachable)
                    connection.cancel()
                case .cancelled:
                    gate.finish(.unreachable)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                gate.finish(.unreachable)
                connection.cancel()
            }
        }
    }
}

// MARK: - Subnet calculator

struct SubnetCalculation: Equatable, Sendable {
    let ip: String
    let prefixLength: Int
    let netmask: String
    let wildcard: String
    let network: String
    let broadcast: String
    let firstHost: String?
    let lastHost: String?
    let totalAddresses: UInt64
    let usableHosts: UInt64
    let scope: String
    let cidr: String

    var usableRange: String {
        guard let firstHost, let lastHost else { return "—" }
        return "\(firstHost) – \(lastHost)"
    }
}

enum SubnetCalculator {
    /// Accepts `a.b.c.d/prefix` or `a.b.c.d/m.m.m.m` (spaces around the slash are tolerated).
    static func parse(_ raw: String) -> SubnetCalculation? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard parts.count == 2, let ip = IPv4.parse(parts[0]) else { return nil }
        let suffix = parts[1]
        let prefix: Int
        if let parsed = Int(suffix) {
            guard (0...32).contains(parsed) else { return nil }
            prefix = parsed
        } else if let maskValue = IPv4.parse(suffix) {
            let parsed = IPv4.prefix(forMask: maskValue)
            // Only contiguous netmasks are valid (e.g. 255.0.255.0 is rejected).
            guard IPv4.mask(forPrefix: parsed) == maskValue else { return nil }
            prefix = parsed
        } else {
            return nil
        }

        let mask = IPv4.mask(forPrefix: prefix)
        let wildcard = ~mask
        let networkValue = IPv4.network(ip: ip, prefix: prefix)
        let broadcastValue = IPv4.broadcast(ip: ip, prefix: prefix)
        let total = UInt64(1) << UInt64(32 - prefix)
        let usable: UInt64
        let firstHost: String?
        let lastHost: String?
        switch prefix {
        case 32:
            usable = 1
            firstHost = IPv4.string(ip)
            lastHost = IPv4.string(ip)
        case 31:
            // RFC 3021 point-to-point link: both addresses are usable.
            usable = 2
            firstHost = IPv4.string(networkValue)
            lastHost = IPv4.string(broadcastValue)
        default:
            usable = total - 2
            firstHost = IPv4.string(networkValue + 1)
            lastHost = IPv4.string(broadcastValue - 1)
        }

        let scope: String
        if IPv4.isLinkLocal(ip) {
            scope = L("链路本地", "Link-Local")
        } else if IPv4.isCarrierGradeNAT(ip) {
            scope = L("运营商级 NAT", "Carrier-Grade NAT")
        } else if IPv4.isRFC1918Private(ip) {
            scope = L("私有地址 (RFC 1918)", "Private (RFC 1918)")
        } else if IPv4.isMulticastOrReserved(ip) {
            scope = L("保留 / 组播地址", "Reserved / Multicast")
        } else {
            scope = L("公网地址", "Public")
        }

        return SubnetCalculation(
            ip: IPv4.string(ip),
            prefixLength: prefix,
            netmask: IPv4.string(mask),
            wildcard: IPv4.string(wildcard),
            network: IPv4.string(networkValue),
            broadcast: IPv4.string(broadcastValue),
            firstHost: firstHost,
            lastHost: lastHost,
            totalAddresses: total,
            usableHosts: usable,
            scope: scope,
            cidr: "\(IPv4.string(networkValue))/\(prefix)"
        )
    }
}
