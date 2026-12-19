import Foundation

extension String {
    /// Decodes a NUL-terminated C character buffer (stopping at the first zero byte) without
    /// the deprecated `String(cString: [CChar])` overload.
    init(cBuffer buffer: [CChar]) {
        let end = buffer.firstIndex(of: 0) ?? buffer.endIndex
        self = String(decoding: buffer[..<end].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

// MARK: - IPv4 helpers

/// Small, allocation-free IPv4 utility set used across scanners and tests.
/// Addresses are represented as host-order UInt32 values (192.168.1.1 == 0xC0A80101).
enum IPv4 {
    static func parse(_ string: String) -> UInt32? {
        var addr = in_addr()
        guard inet_pton(AF_INET, string, &addr) == 1 else { return nil }
        return UInt32(bigEndian: addr.s_addr)
    }

    static func string(_ value: UInt32) -> String {
        var addr = in_addr(s_addr: value.bigEndian)
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN))
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func mask(forPrefix prefix: Int) -> UInt32 {
        let clamped = min(max(prefix, 0), 32)
        if clamped == 0 { return 0 }
        return ~UInt32(0) << UInt32(32 - clamped)
    }

    static func prefix(forMask mask: UInt32) -> Int {
        mask.nonzeroBitCount
    }

    static func network(ip: UInt32, prefix: Int) -> UInt32 {
        ip & mask(forPrefix: prefix)
    }

    static func broadcast(ip: UInt32, prefix: Int) -> UInt32 {
        network(ip: ip, prefix: prefix) | ~mask(forPrefix: prefix)
    }

    /// Usable host addresses, excluding network and broadcast addresses for prefixes <= 30.
    static func hostRange(ip: UInt32, prefix: Int) -> ClosedRange<UInt32>? {
        guard prefix <= 30 else { return nil }
        let net = network(ip: ip, prefix: prefix)
        let bcast = broadcast(ip: ip, prefix: prefix)
        guard bcast > net + 1 else { return nil }
        return (net + 1)...(bcast - 1)
    }

    static func hostCount(prefix: Int) -> Int {
        guard prefix <= 30 else { return 0 }
        return max(0, (1 << (32 - prefix)) - 2)
    }

    static func contains(ip: UInt32, network net: UInt32, prefix: Int) -> Bool {
        (ip & mask(forPrefix: prefix)) == (net & mask(forPrefix: prefix))
    }

    static func isPrivate(_ value: UInt32) -> Bool {
        let a = (value >> 24) & 0xFF
        let b = (value >> 16) & 0xFF
        return a == 10
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168)
            || (a == 169 && b == 254)
            || (a == 100 && (64...127).contains(b))
    }

    static func isLinkLocal(_ value: UInt32) -> Bool {
        (value >> 16) == 0xA9FE
    }

    static func isCarrierGradeNAT(_ value: UInt32) -> Bool {
        let a = (value >> 24) & 0xFF
        let b = (value >> 16) & 0xFF
        return a == 100 && (64...127).contains(b)
    }

    static func isRFC1918Private(_ value: UInt32) -> Bool {
        let a = (value >> 24) & 0xFF
        let b = (value >> 16) & 0xFF
        return a == 10
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168)
    }

    static func isMulticastOrReserved(_ value: UInt32) -> Bool {
        let a = (value >> 24) & 0xFF
        return a == 0 || a >= 224
    }
}

// MARK: - Interfaces

/// Interface display names are stored in a canonical form and localized when displayed,
/// so switching the in-app language updates existing snapshots without rescanning.
func localizedInterfaceName(_ canonical: String) -> String {
    switch canonical {
    case "Ethernet": return L("以太网", "Ethernet")
    case "Loopback": return L("回环", "Loopback")
    case "Thunderbolt Ethernet": return L("雷雳以太网", "Thunderbolt Ethernet")
    case "Bluetooth PAN": return L("蓝牙 PAN", "Bluetooth PAN")
    case "Bridge": return L("桥接网络", "Bridge")
    case "Ethernet / Network": return L("以太网 / 网络接口", "Ethernet / Network")
    case "Bridge Network": return L("桥接网络", "Bridge Network")
    case "VPN Tunnel": return L("VPN 隧道", "VPN Tunnel")
    default: return canonical
    }
}

struct IPv4Network: Identifiable, Hashable, Sendable {
    let address: UInt32
    let netmask: UInt32
    let prefixLength: Int

    var id: String { "\(addressString)/\(prefixLength)" }
    var addressString: String { IPv4.string(address) }
    var netmaskString: String { IPv4.string(netmask) }
    var networkAddress: UInt32 { IPv4.network(ip: address, prefix: prefixLength) }
    var broadcastAddress: UInt32 { IPv4.broadcast(ip: address, prefix: prefixLength) }
    var networkString: String { IPv4.string(networkAddress) }
    var broadcastString: String { IPv4.string(broadcastAddress) }
    var hostCount: Int { IPv4.hostCount(prefix: prefixLength) }
    var cidr: String { "\(addressString)/\(prefixLength)" }
}

struct NetworkInterfaceInfo: Identifiable, Hashable, Sendable {
    let name: String
    let displayName: String
    let isUp: Bool
    let isRunning: Bool
    let isLoopback: Bool
    let isPointToPoint: Bool
    let macAddress: String?
    let ipv4: [IPv4Network]
    let ipv6: [String]
    let index: UInt32

    var id: String { name }
    var primaryIPv4: IPv4Network? { ipv4.first }
    var kindLabel: String { displayName.isEmpty ? name : localizedInterfaceName(displayName) }

    var isScannable: Bool {
        guard isUp, isRunning, !isLoopback, !isPointToPoint, let net = primaryIPv4 else { return false }
        let hosts = net.hostCount
        return hosts >= 2 && hosts <= 4094
    }
}

// MARK: - Interfaces for LAN scan

/// One of this Mac's own IPv4 interface addresses. When it lies inside the scanned subnet it can
/// optionally be included in LAN results (marked "This Mac") with its interface identity.
struct LocalHostInfo: Hashable, Sendable {
    let ip: String
    let macAddress: String?
    let interfaceName: String
    let interfaceDisplayName: String
    let hostname: String?
    /// This Mac's marketing model name (e.g. "Mac mini (M4, 2024)").
    var identification: String? = nil
}

struct LANInterface: Identifiable, Hashable, Sendable {
    let name: String
    let displayName: String
    let network: IPv4Network
    let macAddress: String?
    let index: UInt32
    let isPrimary: Bool
    let gateway: String?

    var id: String { "\(name)-\(network.addressString)" }
    var title: String { displayName.isEmpty ? name : localizedInterfaceName(displayName) }
    var hostCount: Int { network.hostCount }
    var isSupported: Bool { hostCount >= 2 && hostCount <= 4094 }
}

struct NetworkSnapshot: Sendable {
    var hostName: String
    var interfaces: [NetworkInterfaceInfo]
    var primaryInterfaceName: String?
    var defaultGateway: String?
    var dnsServers: [String]
    var searchDomains: [String]

    var primaryInterface: NetworkInterfaceInfo? {
        if let primaryInterfaceName, let match = interfaces.first(where: { $0.name == primaryInterfaceName }) {
            return match
        }
        return interfaces.first(where: { $0.isUp && !$0.isLoopback && $0.primaryIPv4 != nil })
    }

    var activeInterfaces: [NetworkInterfaceInfo] {
        interfaces.filter { $0.isUp && !$0.isLoopback && $0.primaryIPv4 != nil }
    }

    var localIPv4Addresses: Set<String> {
        Set(interfaces.flatMap { $0.ipv4.map(\.addressString) })
    }

    func lanInterfaces() -> [LANInterface] {
        let prim = primaryInterface?.name
        var result: [LANInterface] = []
        for iface in interfaces {
            guard iface.isUp, iface.isRunning, !iface.isLoopback, !iface.isPointToPoint,
                  let net = iface.primaryIPv4 else { continue }
            result.append(LANInterface(
                name: iface.name,
                displayName: iface.displayName,
                network: net,
                macAddress: iface.macAddress,
                index: iface.index,
                isPrimary: iface.name == prim,
                gateway: iface.name == prim ? defaultGateway : nil
            ))
        }
        return result.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            if lhs.isSupported != rhs.isSupported { return lhs.isSupported }
            return lhs.name < rhs.name
        }
    }
}

// MARK: - LAN scan models

enum DiscoveryMethod: String, Hashable, Sendable, CaseIterable {
    case icmp = "ICMP"
    case arp = "ARP"
    case tcp = "TCP"
    case bonjour = "Bonjour"
}

enum DeviceKind: String, Hashable, Sendable {
    case router
    case computer
    case phone
    case tablet
    case printer
    case tv
    case speaker
    case nas
    case iot
    case unknown

    var label: String {
        switch self {
        case .router: L("路由器 / 网关", "Router / Gateway")
        case .computer: L("电脑", "Computer")
        case .phone: L("手机", "Phone")
        case .tablet: L("平板", "Tablet")
        case .printer: L("打印机", "Printer")
        case .tv: L("电视 / 投影", "TV / Projector")
        case .speaker: L("音箱 / 音频", "Speaker / Audio")
        case .nas: L("NAS / 存储", "NAS / Storage")
        case .iot: L("智能家居", "Smart Home")
        case .unknown: L("未知设备", "Unknown Device")
        }
    }

    var symbolName: String {
        switch self {
        case .router: "wifi.router"
        case .computer: "desktopcomputer"
        case .phone: "iphone"
        case .tablet: "ipad"
        case .printer: "printer"
        case .tv: "appletv"
        case .speaker: "hifispeaker"
        case .nas: "externaldrive.connected.to.line.below"
        case .iot: "house"
        case .unknown: "questionmark.circle"
        }
    }
}

struct OpenPort: Identifiable, Hashable, Sendable {
    let port: Int
    let service: String
    let latencyMS: Double?

    var id: Int { port }
    var displayService: String { service.isEmpty ? L("未知服务", "Unknown Service") : service }
}

struct BonjourService: Identifiable, Hashable, Sendable {
    let name: String
    let type: String
    let port: Int
    let hostname: String?
    let txt: [String: String]

    var id: String { "\(type)|\(name)|\(port)" }

    var friendlyType: String { PortCatalog.bonjourTypeLabel(type) }

    var cleanedName: String {
        // RAOP instances often look like "AABBCCDDEEFF@Living Room".
        if let at = name.firstIndex(of: "@") {
            let prefix = name[..<at]
            if prefix.count >= 8, prefix.allSatisfy({ $0.isHexDigit }) {
                return String(name[name.index(after: at)...])
            }
        }
        return name
    }
}

struct DiscoveredDevice: Identifiable, Hashable, Sendable {
    let ip: String
    var macAddress: String?
    var vendor: String?
    var hostname: String?
    var bonjourName: String?
    var openPorts: [OpenPort]
    var bonjourServices: [BonjourService]
    var latencyMS: Double?
    var discoveryMethods: Set<DiscoveryMethod>
    var lastSeen: Date
    var isGateway: Bool
    /// Latency breakdown: ICMP echo round-trip and the fastest TCP handshake to an open port.
    var icmpLatencyMS: Double? = nil
    var tcpLatencyMS: Double? = nil
    /// True when this entry is one of this Mac's own interface addresses on the scanned subnet.
    var isLocal: Bool = false
    /// BSD interface backing a local entry (e.g. `en0`).
    var localInterfaceName: String? = nil
    /// Canonical display name of the local interface (e.g. `Ethernet`, `Wi-Fi`).
    var localInterfaceDisplayName: String? = nil
    /// Hostname from reverse DNS (PTR), e.g. `oneplus-pad-pro` or `mac-mini`.
    var dnsName: String? = nil
    /// Hostname advertised through Bonjour / mDNS (SRV target), e.g. `Mac-mini.local`.
    var mdnsName: String? = nil
    /// SMB / NetBIOS computer name (NBSTAT suffix 0x20 / 0x00), e.g. `MAC-MINI`.
    var smbName: String? = nil
    /// SMB workgroup / domain name (NBSTAT group names), e.g. `WORKGROUP`.
    var smbDomain: String? = nil
    /// Device model ("Identification"), e.g. `Mac mini (M4, 2024)`.
    var identification: String? = nil
    /// Link-local IPv6 addresses (fe80::/10) learned from ICMPv6 / NDP / AAAA.
    var ipv6LinkLocal: [String] = []
    /// Global unicast or unique-local IPv6 addresses.
    var ipv6Global: [String] = []
    /// User-assigned display name (persisted alias); overrides all discovered names.
    var customName: String? = nil
    /// On-demand service fingerprints (banners, HTTP titles, TLS certificate info) by port.
    var fingerprints: [ServiceFingerprint] = []

    /// Localized "Ethernet (en0)" label for local entries.
    var localInterfaceLabel: String? {
        guard let localInterfaceName else { return nil }
        let display = localInterfaceDisplayName.map(localizedInterfaceName) ?? ""
        guard !display.isEmpty, display != localInterfaceName else { return localInterfaceName }
        return "\(display) (\(localInterfaceName))"
    }

    var id: String { ip }

    /// First three octets of the MAC address (IEEE OUI), when available.
    var macOUIPrefix: String? {
        guard let macAddress else { return nil }
        let octets = macAddress.split(separator: ":").prefix(3)
        guard octets.count == 3 else { return nil }
        return octets.joined(separator: ":")
    }

    /// The IEEE locally-administered bit (0x02 in the first octet) marks randomized / virtual MACs.
    var isLocallyAdministeredMAC: Bool {
        guard let macAddress,
              let first = macAddress.split(separator: ":").first,
              let value = Int(first, radix: 16) else { return false }
        return (value & 0x02) != 0
    }

    var ipAddressScopeLabel: String {
        guard let value = IPv4.parse(ip) else { return L("未知", "Unknown") }
        if IPv4.isLinkLocal(value) { return L("链路本地", "Link-Local") }
        if IPv4.isCarrierGradeNAT(value) { return L("运营商级 NAT", "Carrier-Grade NAT") }
        if IPv4.isRFC1918Private(value) { return L("私有地址 (RFC 1918)", "Private (RFC 1918)") }
        if IPv4.isMulticastOrReserved(value) { return L("保留地址", "Reserved") }
        return L("公网地址", "Public")
    }

    /// Lowest of the measured ICMP and TCP latencies (falls back to the legacy combined value).
    var bestLatencyMS: Double? {
        let values = [icmpLatencyMS, tcpLatencyMS].compactMap { $0 }
        return values.min() ?? latencyMS
    }

    var latencySourceLabel: String? {
        switch (icmpLatencyMS != nil, tcpLatencyMS != nil) {
        case (true, true): return "ICMP + TCP"
        case (true, false): return "ICMP"
        case (false, true): return "TCP"
        default: return nil
        }
    }

    var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        if let bonjourName, !bonjourName.isEmpty { return bonjourName }
        if let hostname, !hostname.isEmpty {
            let trimmed = hostname.hasSuffix(".local") ? String(hostname.dropLast(6)) : hostname
            if !trimmed.isEmpty { return trimmed }
        }
        if let smbName, !smbName.isEmpty { return smbName }
        if isGateway { return L("网关设备", "Gateway") }
        // Short vendor names make friendly titles ("Nintendo"), while long corporate
        // names stay in the vendor chip so the title does not turn into a truncated legal name.
        if let vendor, !vendor.isEmpty, vendor.count <= 18 { return vendor }
        return L("未知设备", "Unknown Device")
    }

    var kind: DeviceKind {
        DeviceKind.infer(device: self)
    }

    /// Stable key for persisted custom names: the MAC address when available, otherwise the IP.
    var aliasKey: String {
        if let macAddress, !macAddress.isEmpty { return "mac:\(macAddress.uppercased())" }
        return "ip:\(ip)"
    }

    /// Hostname to show next to the IP only when it adds information beyond the display name
    /// (so `Mac-mini` with hostname `Mac-mini.local` does not repeat itself).
    var secondaryHostname: String? {
        guard let hostname, !hostname.isEmpty else { return nil }
        var cleaned = hostname
        if cleaned.lowercased().hasSuffix(".local") { cleaned.removeLast(6) }
        return cleaned.lowercased() == displayName.lowercased() ? nil : hostname
    }

    var sortedPorts: [OpenPort] { openPorts.sorted { $0.port < $1.port } }

    /// The first Bonjour instance name that represents the device itself.
    var primaryBonjourTypeLabel: String? {
        bonjourServices.first(where: { !$0.friendlyType.isEmpty })?.friendlyType
    }
}

extension DeviceKind {
    static func infer(device: DiscoveredDevice) -> DeviceKind {
        let services = device.bonjourServices.map { $0.type.lowercased() + " " + $0.cleanedName.lowercased() }
        let serviceBlob = services.joined(separator: " ")
        let nameBlob = device.displayName + " " + (device.bonjourName ?? "") + " " + (device.hostname ?? "") + " " + (device.vendor ?? "") + " " + (device.identification ?? "") + " " + (device.smbName ?? "")
        let lowerName = nameBlob.lowercased()
        let ports = Set(device.openPorts.map(\.port))

        if device.isGateway { return .router }
        if device.isLocal { return .computer }
        if serviceBlob.contains("_ipp.") || serviceBlob.contains("_printer.") || serviceBlob.contains("_pdl-datastream.")
            || ports.contains(9100) || ports.contains(515) || ports.contains(631) {
            return .printer
        }
        if serviceBlob.contains("_companion-link.") || serviceBlob.contains("_apple-mobdev2.") {
            if lowerName.contains("ipad") { return .tablet }
            if lowerName.contains("iphone") || lowerName.contains("ipod") { return .phone }
            if lowerName.contains("mac") || lowerName.contains("macbook") || lowerName.contains("imac") { return .computer }
        }
        if lowerName.contains("ipad") { return .tablet }
        if lowerName.contains("iphone") || lowerName.contains("android") || lowerName.contains("pixel") || lowerName.contains("galaxy") {
            return .phone
        }
        if serviceBlob.contains("_googlecast.") || serviceBlob.contains("_airplay.") || serviceBlob.contains("_raop.") {
            if lowerName.contains("tv") || lowerName.contains("appletv") || lowerName.contains("电视") || lowerName.contains("投影") {
                return .tv
            }
            return .speaker
        }
        if serviceBlob.contains("_smb.") || serviceBlob.contains("_afpovertcp.") || lowerName.contains("nas")
            || lowerName.contains("synology") || lowerName.contains("qnap") || lowerName.contains("homelab")
            || ports.contains(445) && ports.contains(548) {
            return .nas
        }
        if ports.contains(3389) || lowerName.contains("windows") || lowerName.contains("mac") || lowerName.contains("linux")
            || ports.contains(22) || ports.contains(5900) {
            return .computer
        }
        if serviceBlob.contains("_miot") || serviceBlob.contains("_homekit") || serviceBlob.contains("_hap.")
            || serviceBlob.contains("_matter.") || ports.contains(1883) || lowerName.contains("gateway") {
            return .iot
        }
        if lowerName.contains("router") || lowerName.contains("gateway") || lowerName.contains("路由") {
            return .router
        }
        return .unknown
    }
}

// MARK: - Scan configuration

enum ScanProfile: String, CaseIterable, Identifiable, Sendable {
    case quick
    case balanced
    case deep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quick: L("极速", "Quick")
        case .balanced: L("均衡", "Balanced")
        case .deep: L("深度", "Deep")
        }
    }

    var subtitle: String {
        switch self {
        case .quick: L("约 2–3 秒 · 快速了解网络", "~2–3 s · Fast overview")
        case .balanced: L("约 4–5 秒 · 推荐", "~4–5 s · Recommended")
        case .deep: L("约 5–7 秒 · 更多端口", "~5–7 s · More ports")
        }
    }

    var symbolName: String {
        switch self {
        case .quick: "bolt.fill"
        case .balanced: "scalemass.fill"
        case .deep: "scope"
        }
    }

    var discoveryPorts: [Int] {
        switch self {
        case .quick:
            [22, 80, 443, 445, 5000, 7000, 8080, 8443]
        case .balanced:
            [22, 53, 80, 139, 443, 445, 548, 554, 631, 1883, 3389, 5000, 5900, 7000,
             8008, 8009, 8080, 8443, 9100, 62078]
        case .deep:
            PortCatalog.topPorts(64)
        }
    }

    var connectTimeout: TimeInterval {
        switch self {
        case .quick: 0.22
        case .balanced: 0.32
        case .deep: 0.40
        }
    }

    var pingTimeout: TimeInterval {
        switch self {
        case .quick: 0.55
        case .balanced: 0.85
        case .deep: 1.05
        }
    }

    var bonjourDuration: TimeInterval {
        switch self {
        case .quick: 1.1
        case .balanced: 1.8
        case .deep: 2.6
        }
    }

    /// Upper bound for the concurrent PTR hostname lookups after discovery finishes.
    var reverseDNSTimeout: TimeInterval {
        switch self {
        case .quick: 0.7
        case .balanced: 1.1
        case .deep: 1.5
        }
    }

    /// Per-host timeout for NetBIOS / SMB name queries.
    var netbiosTimeout: TimeInterval {
        switch self {
        case .quick: 0.55
        case .balanced: 0.8
        case .deep: 1.0
        }
    }

    /// Duration of the ICMPv6 link-local probe (all-nodes multicast + EUI-64 unicast).
    var ipv6ProbeTimeout: TimeInterval {
        switch self {
        case .quick: 0.35
        case .balanced: 0.5
        case .deep: 0.65
        }
    }

    /// Upper bound for AAAA hostname resolution.
    var ipv6NameTimeout: TimeInterval {
        switch self {
        case .quick: 0.5
        case .balanced: 0.7
        case .deep: 0.9
        }
    }

    var concurrency: Int {
        switch self {
        case .quick: 320
        case .balanced: 448
        case .deep: 576
        }
    }
}
