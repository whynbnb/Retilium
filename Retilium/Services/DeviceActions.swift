import Foundation
import Darwin

/// Wake-on-LAN helper: builds the standard 6-byte `0xFF` prefix followed by sixteen copies of the
/// target MAC address and sends it as a UDP broadcast. No privileges or helper tools are required.
enum WakeOnLAN {
    static let defaultPort: UInt16 = 9

    /// Normalizes MAC input in colon, dash, dot-separated or bare 12-hex-digit form to
    /// upper-case colon notation. Rejects multicast, broadcast and all-zero addresses.
    static func normalizedMAC(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "0123456789abcdefABCDEF:-. ")
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        let hex = trimmed.filter { $0.isHexDigit }
        guard hex.count == 12 else { return nil }
        let first = Int(hex.prefix(2), radix: 16) ?? 0
        // The multicast bit is the least significant bit of the first octet.
        guard (first & 0x01) == 0, hex != "000000000000" else { return nil }
        var octets: [String] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            octets.append(hex[index..<next].uppercased())
            index = next
        }
        return octets.joined(separator: ":")
    }

    /// 102-byte magic packet: 6 × 0xFF followed by 16 × the 6-byte MAC address.
    static func magicPacket(forMAC raw: String) -> Data? {
        guard let mac = normalizedMAC(raw) else { return nil }
        let bytes = mac.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard bytes.count == 6 else { return nil }
        var packet = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 {
            packet.append(contentsOf: bytes)
        }
        return packet
    }

    /// Broadcast destinations used for a device: limited broadcast, the subnet's directed
    /// broadcast (when the IP and prefix are known) and the device's own unicast address.
    static func broadcastTargets(forIP ip: String?, prefixLength: Int?) -> [String] {
        var targets = ["255.255.255.255"]
        if let ip, let value = IPv4.parse(ip) {
            let prefix = prefixLength ?? 24
            let directed = IPv4.string(IPv4.broadcast(ip: value, prefix: min(max(prefix, 0), 32)))
            if directed != "255.255.255.255" { targets.append(directed) }
            targets.append(ip)
        }
        return targets
    }

    static func send(magicPacket packet: Data, to targets: [String], port: UInt16 = defaultPort) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: sendSync(packet: packet, targets: targets, port: port))
            }
        }
    }

    private static func sendSync(packet: Data, targets: [String], port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var enabled: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &enabled, socklen_t(MemoryLayout<Int32>.size))

        var sentAny = false
        for target in targets {
            guard let value = IPv4.parse(target) else { continue }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr = in_addr(s_addr: value.bigEndian)
            let sent = packet.withUnsafeBytes { rawBuffer in
                withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                        sendto(
                            fd,
                            rawBuffer.baseAddress,
                            packet.count,
                            0,
                            sockaddrPointer,
                            socklen_t(MemoryLayout<sockaddr_in>.size)
                        )
                    }
                }
            }
            if sent == packet.count { sentAny = true }
        }
        return sentAny
    }
}

/// Builds the URLs and commands offered by device quick actions.
enum DeviceActionLinks {
    /// Web ports in preference order, pairing HTTPS ports with their scheme.
    private static let webCandidates: [(port: Int, scheme: String)] = [
        (443, "https"), (8443, "https"), (80, "http"), (8080, "http"), (8000, "http"),
        (8008, "http"), (5000, "http"), (3000, "http"), (8888, "http"), (9000, "http")
    ]

    static func webURL(for device: DiscoveredDevice) -> URL? {
        let open = Set(device.openPorts.map(\.port))
        guard let match = webCandidates.first(where: { open.contains($0.port) }) else { return nil }
        let isDefaultPort = (match.scheme == "https" && match.port == 443) || (match.scheme == "http" && match.port == 80)
        let host = device.ip.contains(":") ? "[\(device.ip)]" : device.ip
        let string = isDefaultPort ? "\(match.scheme)://\(host)" : "\(match.scheme)://\(host):\(match.port)"
        return URL(string: string)
    }

    static func fileShareURL(for device: DiscoveredDevice) -> URL? {
        let open = Set(device.openPorts.map(\.port))
        if open.contains(445) { return URL(string: "smb://\(device.ip)") }
        if open.contains(548) { return URL(string: "afp://\(device.ip)") }
        return nil
    }

    static func sshCommand(for device: DiscoveredDevice) -> String {
        "ssh \(device.ip)"
    }

    static func sshURL(for device: DiscoveredDevice) -> URL? {
        URL(string: "ssh://\(device.ip)")
    }

    /// Multi-line plain-text summary suitable for pasting into a chat or ticket.
    static func summary(for device: DiscoveredDevice) -> String {
        var lines: [String] = []
        lines.append("\(device.displayName) (\(device.ip))")
        if let mac = device.macAddress { lines.append("MAC: \(mac)") }
        if let vendor = device.vendor { lines.append("\(L("厂商", "Vendor")): \(vendor)") }
        if let identification = device.identification { lines.append("\(L("型号", "Model")): \(identification)") }
        if let hostname = device.hostname { lines.append("\(L("主机名", "Hostname")): \(hostname)") }
        if let latency = device.bestLatencyMS { lines.append("\(L("延迟", "Latency")): \(String(format: "%.1f ms", latency))") }
        let ports = device.sortedPorts
        if !ports.isEmpty {
            lines.append("\(L("开放端口", "Open Ports")): \(ports.map { String($0.port) }.joined(separator: ", "))")
        }
        if !device.bonjourServices.isEmpty {
            lines.append("Bonjour: \(device.bonjourServices.map(\.friendlyType).uniqued().joined(separator: ", "))")
        }
        if !device.ipv6LinkLocal.isEmpty { lines.append("IPv6 LL: \(device.ipv6LinkLocal.joined(separator: ", "))") }
        if !device.ipv6Global.isEmpty { lines.append("IPv6: \(device.ipv6Global.joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }
}
