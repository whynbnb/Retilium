import Foundation

/// Machine-readable export formats for LAN scan results.
enum LANExportFormat: String, CaseIterable, Identifiable {
    case csv
    case json

    var id: String { rawValue }

    var title: String {
        switch self {
        case .csv: L("CSV 表格…", "CSV Spreadsheet…")
        case .json: L("JSON 数据…", "JSON Data…")
        }
    }

    var fileExtension: String { rawValue }
}

/// Serializable snapshot of LAN devices, used for JSON export and available to other features.
struct LANExportDocument: Codable, Sendable {
    struct InterfaceInfo: Codable, Sendable {
        let name: String
        let title: String
        let cidr: String
        let gateway: String?
    }

    struct PortInfo: Codable, Sendable {
        let port: Int
        let service: String
        let latency_ms: Double?
    }

    struct ServiceInfo: Codable, Sendable {
        let name: String
        let type: String
        let port: Int
        let hostname: String?
        let txt: [String: String]
    }

    struct FingerprintInfo: Codable, Sendable {
        let port: Int
        let banner: String?
        let server: String?
        let title: String?
        let tls_subject: String?
        let tls_issuer: String?
        let tls_not_after: Date?
    }

    struct DeviceInfo: Codable, Sendable {
        let name: String
        let custom_name: String?
        let ip: String
        let mac: String?
        let vendor: String?
        let kind: String
        let identification: String?
        let hostname: String?
        let mdns_name: String?
        let dns_name: String?
        let smb_name: String?
        let smb_domain: String?
        let latency_ms: Double?
        let icmp_latency_ms: Double?
        let tcp_latency_ms: Double?
        let is_gateway: Bool
        let is_local: Bool
        let interface: String?
        let ipv6_link_local: [String]
        let ipv6_global: [String]
        let open_ports: [PortInfo]
        let bonjour_services: [ServiceInfo]
        let fingerprints: [FingerprintInfo]?
        let discovery_methods: [String]
        let last_seen: Date
    }

    let generated_at: Date
    let scanned_at: Date?
    let interface: InterfaceInfo?
    let device_count: Int
    let devices: [DeviceInfo]
}

enum LANExporter {
    /// Column order used by the CSV export.
    static let csvColumns = [
        "Name", "Custom Name", "IP", "MAC", "Vendor", "Kind", "Identification", "Hostname",
        "mDNS Name", "DNS Name", "SMB Name", "SMB Domain", "Latency (ms)", "ICMP (ms)", "TCP (ms)",
        "Open Ports", "Bonjour Services", "IPv6 Link-Local", "IPv6 Global", "Discovery Methods",
        "Gateway", "This Mac", "Interface", "Last Seen"
    ]

    static func document(
        devices: [DiscoveredDevice],
        scannedAt: Date?,
        interface: LANInterface?,
        generatedAt: Date = Date()
    ) -> LANExportDocument {
        let sorted = devices.sorted { (IPv4.parse($0.ip) ?? 0) < (IPv4.parse($1.ip) ?? 0) }
        let deviceInfos = sorted.map { device in
            LANExportDocument.DeviceInfo(
                name: device.displayName,
                custom_name: device.customName,
                ip: device.ip,
                mac: device.macAddress,
                vendor: device.vendor,
                kind: device.kind.rawValue,
                identification: device.identification,
                hostname: device.hostname,
                mdns_name: device.mdnsName,
                dns_name: device.dnsName,
                smb_name: device.smbName,
                smb_domain: device.smbDomain,
                latency_ms: device.bestLatencyMS,
                icmp_latency_ms: device.icmpLatencyMS,
                tcp_latency_ms: device.tcpLatencyMS,
                is_gateway: device.isGateway,
                is_local: device.isLocal,
                interface: device.localInterfaceName,
                ipv6_link_local: device.ipv6LinkLocal,
                ipv6_global: device.ipv6Global,
                open_ports: device.sortedPorts.map {
                    LANExportDocument.PortInfo(port: $0.port, service: $0.service, latency_ms: $0.latencyMS)
                },
                bonjour_services: device.bonjourServices.map {
                    LANExportDocument.ServiceInfo(name: $0.name, type: $0.type, port: $0.port, hostname: $0.hostname, txt: $0.txt)
                },
                fingerprints: device.fingerprints.isEmpty ? nil : device.fingerprints.map {
                    LANExportDocument.FingerprintInfo(
                        port: $0.port, banner: $0.banner, server: $0.server, title: $0.title,
                        tls_subject: $0.tlsSubject, tls_issuer: $0.tlsIssuer, tls_not_after: $0.tlsNotAfter
                    )
                },
                discovery_methods: DiscoveryMethod.allCases.filter { device.discoveryMethods.contains($0) }.map(\.rawValue),
                last_seen: device.lastSeen
            )
        }
        let interfaceInfo = interface.map {
            LANExportDocument.InterfaceInfo(
                name: $0.name,
                title: $0.title,
                cidr: $0.network.cidr,
                gateway: $0.gateway
            )
        }
        return LANExportDocument(
            generated_at: generatedAt,
            scanned_at: scannedAt,
            interface: interfaceInfo,
            device_count: deviceInfos.count,
            devices: deviceInfos
        )
    }

    static func jsonData(
        devices: [DiscoveredDevice],
        scannedAt: Date?,
        interface: LANInterface?,
        generatedAt: Date = Date()
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document(devices: devices, scannedAt: scannedAt, interface: interface, generatedAt: generatedAt))
    }

    /// RFC 4180 CSV with a UTF-8 BOM so spreadsheet apps detect the encoding correctly.
    static func csv(
        devices: [DiscoveredDevice],
        scannedAt: Date?,
        interface: LANInterface?,
        generatedAt: Date = Date()
    ) -> String {
        let document = document(devices: devices, scannedAt: scannedAt, interface: interface, generatedAt: generatedAt)
        var lines: [String] = [csvColumns.map(escapeCSV).joined(separator: ",")]
        for device in document.devices {
            let ports = device.open_ports
                .map { $0.service.isEmpty ? String($0.port) : "\($0.port) (\($0.service))" }
                .joined(separator: "; ")
            let services = device.bonjour_services
                .map { "\($0.type)|\($0.name)|\($0.port)" }
                .joined(separator: "; ")
            let row = [
                device.name,
                device.custom_name ?? "",
                device.ip,
                device.mac ?? "",
                device.vendor ?? "",
                device.kind,
                device.identification ?? "",
                device.hostname ?? "",
                device.mdns_name ?? "",
                device.dns_name ?? "",
                device.smb_name ?? "",
                device.smb_domain ?? "",
                formatNumber(device.latency_ms),
                formatNumber(device.icmp_latency_ms),
                formatNumber(device.tcp_latency_ms),
                ports,
                services,
                device.ipv6_link_local.joined(separator: "; "),
                device.ipv6_global.joined(separator: "; "),
                device.discovery_methods.joined(separator: "; "),
                device.is_gateway ? "true" : "false",
                device.is_local ? "true" : "false",
                device.interface ?? "",
                device.last_seen.ISO8601Format()
            ]
            lines.append(row.map(escapeCSV).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func escapeCSV(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    private static func formatNumber(_ value: Double?) -> String {
        guard let value else { return "" }
        return String(format: "%.2f", value)
    }
}

extension JSONDecoder {
    /// Decoder matching the ISO-8601 date strategy used by export documents.
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
