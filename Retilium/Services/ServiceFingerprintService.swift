import Foundation
import Network
import Security
import Darwin

/// Fingerprint gathered from one open TCP port: a protocol banner / HTTP response and, for TLS
/// ports, the peer certificate's subject, issuer and expiry date.
struct ServiceFingerprint: Identifiable, Hashable, Sendable {
    let port: Int
    var banner: String? = nil
    var server: String? = nil
    var title: String? = nil
    var tlsSubject: String? = nil
    var tlsIssuer: String? = nil
    var tlsNotAfter: Date? = nil

    var id: Int { port }

    var isTLS: Bool {
        tlsSubject != nil || tlsIssuer != nil || tlsNotAfter != nil
    }

    var hasContent: Bool {
        banner != nil || server != nil || title != nil || isTLS
    }

    var summary: String {
        var parts: [String] = []
        if let banner, !banner.isEmpty { parts.append(banner) }
        if let server, !server.isEmpty, !parts.contains(where: { $0.localizedCaseInsensitiveContains(server) }) {
            parts.append("Server: \(server)")
        }
        if let title, !title.isEmpty { parts.append(title) }
        if parts.isEmpty, isTLS { parts.append("TLS") }
        return parts.joined(separator: " · ")
    }

    /// Whole days until the TLS certificate expires (negative when already expired).
    func daysUntilExpiry(now: Date = Date()) -> Int? {
        guard let tlsNotAfter else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: tlsNotAfter)
        return calendar.dateComponents([.day], from: start, to: end).day
    }
}

struct HTTPBanner: Equatable, Sendable {
    var statusLine: String
    var server: String?
    var title: String?
}

/// Pure parsers for fingerprint responses (exposed for tests).
enum FingerprintParser {
    static func parseHTTP(_ data: Data) -> HTTPBanner? {
        parseResponse(data, prefix: "HTTP/", extractTitle: true)
    }

    /// Parses an RTSP response head (`RTSP/1.0 200 OK`, `Server: …`) from cameras / NVRs.
    static func parseRTSP(_ data: Data) -> HTTPBanner? {
        parseResponse(data, prefix: "RTSP/", extractTitle: false)
    }

    private static func parseResponse(_ data: Data, prefix: String, extractTitle: Bool) -> HTTPBanner? {
        guard !data.isEmpty else { return nil }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let sections = normalized.components(separatedBy: "\n\n")
        let headerLines = (sections.first ?? normalized).components(separatedBy: "\n")
        guard let first = headerLines.first?.trimmingCharacters(in: .whitespaces),
              first.uppercased().hasPrefix(prefix) else { return nil }
        var server: String?
        for line in headerLines.dropFirst() {
            if line.lowercased().hasPrefix("server:") {
                server = line.dropFirst("server:".count).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        if server?.isEmpty == true { server = nil }
        let title = extractTitle ? FingerprintParser.extractTitle(from: sections.dropFirst().joined(separator: "\n\n")) : nil
        return HTTPBanner(statusLine: first, server: server, title: title)
    }

    /// Returns the first printable line of a server-speaks-first banner (SSH, FTP, SMTP, VNC, …).
    static func parseBanner(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let bytes = [UInt8](data.prefix(2048))
        var line: [UInt8] = []
        var printable = 0
        var considered = 0
        for byte in bytes {
            if byte == 0x0A || byte == 0x0D { break }
            line.append(byte)
            considered += 1
            if (0x20...0x7E).contains(byte) || byte == 0x09 { printable += 1 }
            if line.count >= 160 { break }
        }
        guard considered >= 3, Double(printable) / Double(considered) >= 0.9 else { return nil }
        let text = String(decoding: line, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return String(text.prefix(140))
    }

    static func extractTitle(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<title[^>]*>(.*?)</title>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range),
              match.numberOfRanges > 1,
              let titleRange = Range(match.range(at: 1), in: html) else { return nil }
        var title = String(html[titleRange])
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
            ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " ")
        ]
        for (entity, replacement) in entities {
            title = title.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        title = title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return String(title.prefix(120))
    }
}

/// Probes open TCP ports for service banners, HTTP responses and TLS certificates.
enum ServiceFingerprintService {
    /// Ports that never speak a useful text banner and would only waste the probe timeout.
    static let skippedPorts: Set<Int> = [53, 137, 138, 139, 445, 548, 1883, 3389, 5353, 9100, 62078]
    static let httpPorts: Set<Int> = [
        80, 81, 631, 3000, 3001, 5000, 5985, 8000, 8001, 8002, 8008, 8080, 8081, 8082, 8083,
        8088, 8090, 8123, 8265, 8880, 8888, 8889, 9000, 9001, 9090, 9091, 2375, 7860, 11434,
        32400, 10000
    ]
    static let rtspPorts: Set<Int> = [554, 8554]
    static let tlsPorts: Set<Int> = [
        443, 465, 636, 853, 993, 995, 2376, 4443, 5001, 5061, 5671, 5986, 6443, 8443, 8444,
        8883, 9443
    ]

    /// Fingerprints all open ports on `ip` with bounded concurrency. Ports that return nothing
    /// recognizable are omitted from the result.
    static func scan(ip: String, ports: [Int], timeout: TimeInterval = 1.3) async -> [ServiceFingerprint] {
        guard IPv4.parse(ip) != nil else { return [] }
        let targets = Array(Set(ports)).filter { !skippedPorts.contains($0) }.sorted()
        guard !targets.isEmpty else { return [] }
        var fingerprints: [ServiceFingerprint] = []
        let windowSize = 16
        var index = 0
        while index < targets.count {
            let chunk = Array(targets[index..<min(index + windowSize, targets.count)])
            await withTaskGroup(of: ServiceFingerprint?.self) { group in
                for port in chunk {
                    group.addTask {
                        await probe(ip: ip, port: port, timeout: timeout)
                    }
                }
                for await result in group {
                    if let result { fingerprints.append(result) }
                }
            }
            index += windowSize
        }
        return fingerprints.sorted { $0.port < $1.port }
    }

    /// Probes a single port. `modeOverride` lets tests force HTTP or passive-banner handling on
    /// an arbitrary port.
    static func probe(
        ip: String,
        port: Int,
        timeout: TimeInterval = 1.3,
        modeOverride: ProbeMode? = nil
    ) async -> ServiceFingerprint? {
        guard IPv4.parse(ip) != nil, (1...65535).contains(port) else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: probeSync(ip: ip, port: port, timeout: timeout, modeOverride: modeOverride))
            }
        }
    }

    enum ProbeMode: Sendable {
        case http
        case rtsp
        case tls
        case passive
    }

    // MARK: Synchronous probe (runs on a background thread)

    private struct TLSServerInfo: Sendable {
        var subject: String?
        var issuer: String?
        var notAfter: Date?
    }

    private static func probeSync(ip: String, port: Int, timeout: TimeInterval, modeOverride: ProbeMode?) -> ServiceFingerprint? {
        let mode: ProbeMode
        if let modeOverride {
            mode = modeOverride
        } else if tlsPorts.contains(port) {
            mode = .tls
        } else if rtspPorts.contains(port) {
            mode = .rtsp
        } else if httpPorts.contains(port) {
            mode = .http
        } else {
            mode = .passive
        }

        switch mode {
        case .tls:
            let request = httpRequest(ip: ip, port: port, tls: true)
            let (info, data) = probeTLS(host: ip, port: port, request: request, timeout: timeout)
            var fingerprint = ServiceFingerprint(port: port)
            fingerprint.tlsSubject = info.subject
            fingerprint.tlsIssuer = info.issuer
            fingerprint.tlsNotAfter = info.notAfter
            if let http = FingerprintParser.parseHTTP(data) {
                fingerprint.banner = http.statusLine
                fingerprint.server = http.server
                fingerprint.title = http.title
            }
            return fingerprint.hasContent ? fingerprint : nil

        case .rtsp:
            guard let request = rtspRequest(ip: ip, port: port),
                  let data = plainExchange(ip: ip, port: port, request: request, timeout: timeout, headersOnly: true),
                  let rtsp = FingerprintParser.parseRTSP(data) else { return nil }
            return ServiceFingerprint(port: port, banner: rtsp.statusLine, server: rtsp.server, title: rtsp.title)

        case .http:
            guard let request = httpRequest(ip: ip, port: port, tls: false) else { return nil }
            guard let data = plainExchange(ip: ip, port: port, request: request, timeout: timeout),
                  let http = FingerprintParser.parseHTTP(data) else { return nil }
            return ServiceFingerprint(port: port, banner: http.statusLine, server: http.server, title: http.title)

        case .passive:
            guard let data = plainExchange(ip: ip, port: port, request: nil, timeout: timeout),
                  let banner = FingerprintParser.parseBanner(data) else { return nil }
            return ServiceFingerprint(port: port, banner: banner)
        }
    }

    private static func httpRequest(ip: String, port: Int, tls: Bool) -> Data? {
        let host = (tls && port == 443) || (!tls && port == 80) ? ip : "\(ip):\(port)"
        let request = "GET / HTTP/1.0\r\nHost: \(host)\r\nUser-Agent: Retilium/1.0\r\nAccept: */*\r\nConnection: close\r\n\r\n"
        return request.data(using: .utf8)
    }

    private static func rtspRequest(ip: String, port: Int) -> Data? {
        let request = "OPTIONS rtsp://\(ip):\(port)/ RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: Retilium/1.0\r\n\r\n"
        return request.data(using: .utf8)
    }

    /// Non-blocking TCP connect, optional request write and bounded response read.
    private static func plainExchange(
        ip: String,
        port: Int,
        request: Data?,
        timeout: TimeInterval,
        headersOnly: Bool = false
    ) -> Data? {
        guard let ipValue = IPv4.parse(ip), let portValue = UInt16(exactly: port) else { return nil }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = portValue.bigEndian
        address.sin_addr = in_addr(s_addr: ipValue.bigEndian)
        let connectedImmediately = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if connectedImmediately != 0 {
            guard errno == EINPROGRESS else { return nil }
            var connectPoll = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&connectPoll, 1, Int32(timeout * 1000)) > 0 else { return nil }
            var socketError: Int32 = 0
            var errorLength = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &errorLength) == 0, socketError == 0 else {
                return nil
            }
        }

        if let request, !request.isEmpty {
            let sent = request.withUnsafeBytes { rawBuffer in
                send(fd, rawBuffer.baseAddress, request.count, 0)
            }
            guard sent == request.count else { return nil }
        }

        let deadline = Date().addingTimeInterval(timeout)
        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 2048)
        let maxBytes = 16_384
        while Date() < deadline, response.count < maxBytes {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { break }
            var readPoll = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let polled = poll(&readPoll, 1, Int32(max(1, min(remaining, 0.2) * 1000)))
            if polled == 0 { continue }
            guard polled > 0 else { break }
            let count = recv(fd, &buffer, buffer.count, 0)
            if count > 0 {
                response.append(contentsOf: buffer[0..<count])
                // HTTP responses are complete once headers and at least some body arrived, or
                // once the header terminator is present; waiting for close would waste timeout.
                if request != nil, let text = String(data: response, encoding: .isoLatin1),
                   text.contains("\r\n\r\n") {
                    if headersOnly { break }
                    let body = text.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
                    if body.count >= 64 || text.lowercased().contains("</html") || text.lowercased().contains("</title>") {
                        break
                    }
                    // Keep reading briefly for a body/title if the server is still sending.
                    if let contentLength = contentLength(in: text), body.utf8.count >= contentLength { break }
                }
            } else {
                break
            }
        }
        return response.isEmpty ? nil : response
    }

    private static func contentLength(in headerText: String) -> Int? {
        for line in headerText.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-length:") {
                return Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    // MARK: TLS probe (NWConnection + Security)

    private final class TLSProbeState: @unchecked Sendable {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private var info = TLSServerInfo()
        private var data = Data()
        private var finished = false

        func setInfo(_ value: TLSServerInfo) {
            lock.lock()
            info = value
            lock.unlock()
        }

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        func finish() {
            lock.lock()
            guard !finished else {
                lock.unlock()
                return
            }
            finished = true
            lock.unlock()
            semaphore.signal()
        }

        func wait(timeout: TimeInterval) {
            _ = semaphore.wait(timeout: .now() + timeout)
        }

        func snapshot() -> (TLSServerInfo, Data) {
            lock.lock()
            defer { lock.unlock() }
            return (info, data)
        }
    }

    private static func probeTLS(host: String, port: Int, request: Data?, timeout: TimeInterval) -> (TLSServerInfo, Data) {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            return (TLSServerInfo(), Data())
        }
        let queue = DispatchQueue(label: "me.whynbnb.retilium.fingerprint.tls")
        let tlsOptions = NWProtocolTLS.Options()
        // Local devices commonly present self-signed certificates; read them without rejecting.
        sec_protocol_options_set_verify_block(tlsOptions.securityProtocolOptions, { _, _, complete in
            complete(true)
        }, queue)
        let parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        let state = TLSProbeState()

        connection.stateUpdateHandler = { newState in
            switch newState {
            case .ready:
                if let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata {
                    state.setInfo(extractTLSInfo(metadata.securityProtocolMetadata))
                }
                if let request {
                    connection.send(content: request, completion: .contentProcessed { _ in })
                }
                receiveTLS(connection: connection, state: state, remaining: 16_384)
            case .failed, .waiting, .cancelled:
                state.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout + 0.3) {
            state.finish()
            connection.cancel()
        }
        state.wait(timeout: timeout + 0.8)
        connection.cancel()
        return state.snapshot()
    }

    private static func receiveTLS(connection: NWConnection, state: TLSProbeState, remaining: Int) {
        guard remaining > 0 else {
            state.finish()
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: min(remaining, 4096)) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                state.append(data)
            }
            if isComplete || error != nil || data == nil || data?.isEmpty == true {
                state.finish()
                return
            }
            receiveTLS(connection: connection, state: state, remaining: remaining - (data?.count ?? 0))
        }
    }

    private static func extractTLSInfo(_ metadata: sec_protocol_metadata_t) -> TLSServerInfo {
        var info = TLSServerInfo()
        sec_protocol_metadata_access_peer_certificate_chain(metadata) { certificate in
            guard info.subject == nil else { return }
            let secCertificate = sec_certificate_copy_ref(certificate).takeRetainedValue()
            info.subject = SecCertificateCopySubjectSummary(secCertificate) as String?
            let keys = [kSecOIDX509V1IssuerName, kSecOIDX509V1ValidityNotAfter] as CFArray
            if let values = SecCertificateCopyValues(secCertificate, keys, nil) as? [String: Any] {
                info.issuer = commonName(in: values[kSecOIDX509V1IssuerName as String])
                if let notAfter = values[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any],
                   let raw = notAfter[kSecPropertyKeyValue as String] {
                    if let date = raw as? Date {
                        info.notAfter = date
                    } else if let number = raw as? NSNumber {
                        // SecCertificateCopyValues returns CFAbsoluteTime (seconds since 2001-01-01).
                        info.notAfter = Date(timeIntervalSinceReferenceDate: number.doubleValue)
                    }
                }
            }
        }
        return info
    }

    /// Extracts a human-readable name from a `SecCertificateCopyValues` name section.
    /// Depending on the OS the children are labelled either with OID strings (`2.5.4.3` = CN,
    /// `2.5.4.10` = O) or with English names ("Common Name"). CN is preferred, then O, then the
    /// first non-empty string value.
    private static func commonName(in value: Any?) -> String? {
        if let dictionary = value as? [String: Any] {
            if let label = dictionary[kSecPropertyKeyLabel as String] as? String,
               label == "Common Name" || label == "2.5.4.3",
               let text = dictionary[kSecPropertyKeyValue as String] as? String,
               !text.isEmpty {
                return text
            }
            if let children = dictionary[kSecPropertyKeyValue as String] as? [Any] {
                for child in children {
                    if let found = commonName(in: child) { return found }
                }
                for child in children {
                    if let childDictionary = child as? [String: Any],
                       let text = childDictionary[kSecPropertyKeyValue as String] as? String,
                       !text.isEmpty {
                        return text
                    }
                }
            }
            for child in dictionary.values {
                if let found = commonName(in: child) { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = commonName(in: child) { return found }
            }
        }
        return nil
    }
}
