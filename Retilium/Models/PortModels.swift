import Foundation

// MARK: - Port catalog

enum PortCatalog {
    /// Ordered by how commonly a port is interesting on a home / office LAN.
    private static let entries: [(port: Int, service: String)] = [
        (80, "HTTP"), (443, "HTTPS"), (22, "SSH"), (445, "SMB"), (548, "AFP 文件共享"),
        (3389, "RDP 远程桌面"), (5900, "VNC 屏幕共享"), (139, "NetBIOS"), (53, "DNS"),
        (88, "Kerberos"), (631, "IPP 打印"), (9100, "JetDirect 打印"), (515, "LPD 打印"),
        (7000, "AirPlay"), (5000, "UPnP / AirPlay"), (8008, "HTTP 备用"), (8009, "AJP 连接器"),
        (8080, "HTTP 代理 / 备用"), (8443, "HTTPS 备用"), (8888, "HTTP 备用"),
        (62078, "Apple 同步"), (5357, "WSD 发现"), (554, "RTSP 视频流"), (1883, "MQTT"),
        (49152, "UPnP"), (32400, "Plex 媒体服务器"), (8081, "HTTP 备用"), (8000, "HTTP 备用"),
        (81, "HTTP 备用"), (3000, "Node.js / Grafana"), (8088, "HTTP 备用"), (8090, "HTTP 备用"),
        (9090, "Prometheus / Cockpit"), (5001, "Synology / HTTPS 备用"), (2375, "Docker API"),
        (2376, "Docker TLS"), (9000, "Portainer / PHP-FPM"), (9091, "Transmission"),
        (51413, "Transmission BT"), (8123, "Home Assistant"), (3493, "NUT UPS 监控"),
        (21, "FTP"), (23, "Telnet"), (25, "SMTP"), (110, "POP3"), (143, "IMAP"),
        (993, "IMAPS"), (995, "POP3S"), (465, "SMTPS"), (587, "SMTP 提交"), (389, "LDAP"),
        (636, "LDAPS"), (111, "RPCbind"), (135, "MS RPC"), (427, "SLP"), (873, "rsync"),
        (1080, "SOCKS 代理"), (1433, "SQL Server"), (1521, "Oracle"), (2049, "NFS"),
        (3128, "Squid 代理"), (3306, "MySQL"), (5432, "PostgreSQL"), (5672, "AMQP"),
        (5984, "CouchDB"), (6379, "Redis"), (9200, "Elasticsearch"), (11211, "Memcached"),
        (27017, "MongoDB"), (50000, "Synology DSM"), (5985, "WinRM"), (5986, "WinRM HTTPS"),
        (1880, "Node-RED"), (5555, "ADB 调试"), (7547, "TR-069"), (8291, "MikroTik Winbox"),
        (8728, "MikroTik API"), (10000, "Webmin"), (8554, "RTSP 备用"), (1935, "RTMP 推流"),
        (5060, "SIP"), (5061, "SIP TLS"), (5222, "XMPP"), (6667, "IRC"), (25565, "Minecraft"),
        (19132, "Minecraft 基岩版"), (7680, "Windows 更新传递"), (161, "SNMP"), (137, "NetBIOS 名称"),
        (138, "NetBIOS 数据报"), (5353, "mDNS"), (1900, "SSDP / DLNA"), (67, "DHCP 服务端"),
        (68, "DHCP 客户端"), (123, "NTP 时间同步"), (69, "TFTP"), (179, "BGP"), (500, "IKE / IPsec"),
        (4500, "IPsec NAT-T"), (1194, "OpenVPN"), (51820, "WireGuard"), (1701, "L2TP"),
        (1723, "PPTP"), (3283, "Apple 远程管理"), (5901, "VNC 显示 :1"), (5902, "VNC 显示 :2"),
        (8001, "HTTP 备用"), (8002, "HTTP 备用"), (8082, "HTTP 备用"), (8083, "HTTP 备用"),
        (8444, "HTTPS 备用"), (9001, "Supervisor / Tor"), (9443, "HTTPS 备用"),
        (11434, "Ollama"), (7860, "Gradio"), (8265, "Ray Dashboard"), (8889, "Jupyter"),
        (50000, "SAP / 备用")
    ]

    /// English labels for the catalog entries that carry Chinese descriptions.
    private static let serviceTranslations: [String: String] = [
        "AFP 文件共享": "AFP File Sharing",
        "RDP 远程桌面": "RDP Remote Desktop",
        "VNC 屏幕共享": "VNC Screen Sharing",
        "IPP 打印": "IPP Printing",
        "JetDirect 打印": "JetDirect Printing",
        "LPD 打印": "LPD Printing",
        "HTTP 备用": "HTTP Alt",
        "HTTP 代理 / 备用": "HTTP Proxy / Alt",
        "HTTPS 备用": "HTTPS Alt",
        "Apple 同步": "Apple Sync",
        "WSD 发现": "WSD Discovery",
        "RTSP 视频流": "RTSP Video",
        "Plex 媒体服务器": "Plex Media Server",
        "Synology / HTTPS 备用": "Synology / HTTPS Alt",
        "NUT UPS 监控": "NUT UPS Monitor",
        "SMTP 提交": "SMTP Submission",
        "SOCKS 代理": "SOCKS Proxy",
        "Squid 代理": "Squid Proxy",
        "ADB 调试": "ADB Debug",
        "RTSP 备用": "RTSP Alt",
        "RTMP 推流": "RTMP Streaming",
        "Minecraft 基岩版": "Minecraft Bedrock",
        "Windows 更新传递": "Windows Delivery Optimization",
        "NetBIOS 名称": "NetBIOS Name",
        "NetBIOS 数据报": "NetBIOS Datagram",
        "DHCP 服务端": "DHCP Server",
        "DHCP 客户端": "DHCP Client",
        "NTP 时间同步": "NTP Time Sync",
        "Apple 远程管理": "Apple Remote Desktop",
        "VNC 显示 :1": "VNC Display :1",
        "VNC 显示 :2": "VNC Display :2",
        "SAP / 备用": "SAP / Alt"
    ]

    private static func localizedService(_ name: String) -> String {
        guard !name.isEmpty else { return "" }
        return L(name, serviceTranslations[name] ?? name)
    }

    private static let serviceMap: [Int: String] = {
        var map: [Int: String] = [:]
        for entry in entries where map[entry.port] == nil {
            map[entry.port] = entry.service
        }
        return map
    }()

    private static let orderedPorts: [Int] = {
        var seen = Set<Int>()
        var result: [Int] = []
        for entry in entries where seen.insert(entry.port).inserted {
            result.append(entry.port)
        }
        return result
    }()

    static func topPorts(_ count: Int) -> [Int] {
        Array(orderedPorts.prefix(max(0, count)))
    }

    static var allCatalogPorts: [Int] { orderedPorts }

    static func serviceName(for port: Int, transport: LocalPortTransport = .tcp) -> String {
        // Some catalog entries are UDP-first services; still return a sensible label for TCP probes.
        localizedService(serviceMap[port] ?? "")
    }

    private static let bonjourLabels: [String: (zh: String, en: String)] = [
        "_http._tcp": ("HTTP 网页", "HTTP Web"), "_https._tcp": ("HTTPS 网页", "HTTPS Web"),
        "_ssh._tcp": ("SSH 远程登录", "SSH Remote Login"),
        "_sftp-ssh._tcp": ("SFTP 文件传输", "SFTP File Transfer"), "_smb._tcp": ("SMB 文件共享", "SMB File Sharing"),
        "_afpovertcp._tcp": ("AFP 文件共享", "AFP File Sharing"),
        "_airplay._tcp": ("AirPlay 投屏", "AirPlay Screen"), "_raop._tcp": ("AirPlay 音频", "AirPlay Audio"),
        "_googlecast._tcp": ("Google Cast", "Google Cast"),
        "_ipp._tcp": ("IPP 打印", "IPP Printing"), "_ipps._tcp": ("IPPS 打印", "IPPS Printing"),
        "_printer._tcp": ("LPD 打印", "LPD Printing"),
        "_pdl-datastream._tcp": ("打印数据流", "Print Data Stream"), "_homekit._tcp": ("HomeKit 配件", "HomeKit Accessory"),
        "_hap._tcp": ("HomeKit 配件", "HomeKit Accessory"),
        "_companion-link._tcp": ("Apple 连续互通", "Apple Continuity"), "_device-info._tcp": ("设备信息", "Device Info"),
        "_workstation._tcp": ("工作站", "Workstation"),
        "_rfb._tcp": ("屏幕共享 (VNC)", "Screen Sharing (VNC)"), "_nfs._tcp": ("NFS 文件共享", "NFS File Sharing"),
        "_daap._tcp": ("音乐共享", "Music Sharing"),
        "_dacp._tcp": ("遥控器服务", "Remote Control"), "_spotify-connect._tcp": ("Spotify Connect", "Spotify Connect"),
        "_sonos._tcp": ("Sonos", "Sonos"),
        "_miot-central._tcp": ("小米 IoT 中枢", "Xiaomi IoT Hub"), "_trim_media._tcp": ("媒体服务", "Media Service"),
        "_matter._tcp": ("Matter 智能家居", "Matter Smart Home"),
        "_amzn-wplay._tcp": ("Amazon 投屏", "Amazon Cast"), "_sleep-proxy._udp": ("睡眠代理", "Sleep Proxy"),
        "_rdlink._tcp": ("远程桌面连接", "Remote Desktop"),
        "_apple-mobdev2._tcp": ("Apple 移动设备", "Apple Mobile Device"), "_adisk._tcp": ("Time Machine 磁盘", "Time Machine Disk"),
        "_meshcop._udp": ("Thread 边界路由器", "Thread Border Router"), "_esphomelib._tcp": ("ESPHome", "ESPHome"),
        "_nut._tcp": ("UPS 监控", "UPS Monitor")
    ]

    static func bonjourTypeLabel(_ type: String) -> String {
        let key = type.lowercased()
        if let label = bonjourLabels[key] {
            return L(label.zh, label.en)
        }
        var cleaned = key
        if cleaned.hasPrefix("_") { cleaned.removeFirst() }
        for suffix in ["._tcp", "._udp", "._tcp.local.", "._udp.local."] where cleaned.hasSuffix(suffix) {
            cleaned = String(cleaned.dropLast(suffix.count))
        }
        return cleaned.isEmpty ? type : cleaned
    }
}

// MARK: - Local port occupancy

enum LocalPortTransport: String, Hashable, Sendable, CaseIterable, Identifiable {
    case tcp = "TCP"
    case udp = "UDP"
    var id: String { rawValue }
    var lowercased: String { rawValue.lowercased() }
}

struct LocalPortEntry: Identifiable, Hashable, Sendable {
    let port: Int
    let transport: LocalPortTransport
    let addresses: [String]
    let pid: Int32
    let processName: String
    let user: String
    let executablePath: String?
    let bundleIdentifier: String?
    let isPrivilegedScan: Bool
    var fileDescriptors: [Int] = []
    var parentPID: Int32? = nil
    var parentProcessName: String? = nil
    var processStartedAt: Date? = nil

    var id: String { "\(transport.rawValue)-\(port)-\(pid)" }
    var service: String { PortCatalog.serviceName(for: port, transport: transport) }
    var displayName: String {
        if let service = Optional(service), !service.isEmpty { return service }
        return ""
    }
    var addressSummary: String {
        if addresses.count <= 2 { return addresses.joined(separator: ", ") }
        return addresses.prefix(2).joined(separator: ", ") + " +\(addresses.count - 2)"
    }

    var transportStateLabel: String {
        transport == .tcp ? L("监听 (LISTEN)", "Listening (LISTEN)") : L("已绑定 (UDP)", "Bound (UDP)")
    }

    /// Classifies reachability of the bound socket addresses.
    var bindScopeLabel: String {
        let wildcards: Set<String> = ["*", "0.0.0.0", "::"]
        if addresses.contains(where: { wildcards.contains($0) }) {
            return L("所有接口（通配地址）", "All Interfaces (Wildcard)")
        }
        if !addresses.isEmpty, addresses.allSatisfy({ Self.isLoopbackAddress($0) }) {
            return L("仅本机回环", "Loopback Only")
        }
        return L("指定接口 / 地址", "Specific Interface / Address")
    }

    var addressFamilyLabel: String {
        if addresses == ["*"] { return L("IPv4 / IPv6 通配", "IPv4 / IPv6 Wildcard") }
        let hasV4 = addresses.contains { !$0.contains(":") && $0 != "*" }
        let hasV6 = addresses.contains { $0.contains(":") }
        switch (hasV4, hasV6) {
        case (true, true): return "IPv4 + IPv6"
        case (true, false): return "IPv4"
        case (false, true): return "IPv6"
        default: return L("未知", "Unknown")
        }
    }

    static func addressFamily(_ address: String) -> String {
        if address == "*" { return L("通配", "Wildcard") }
        return address.contains(":") ? "IPv6" : "IPv4"
    }

    static func isLoopbackAddress(_ address: String) -> Bool {
        address == "::1" || address == "localhost" || address.hasPrefix("127.")
    }
}

// MARK: - Port scanning

/// A single TCP probe target. The IPv4 address stays numeric so large host x port matrices do
/// not allocate a String per entry; the dotted-quad text is only produced for open ports.
struct PortTarget: Hashable, Sendable {
    let ipValue: UInt32
    let port: Int

    var ip: String { IPv4.string(ipValue) }

    init(ipValue: UInt32, port: Int) {
        self.ipValue = ipValue
        self.port = port
    }
}

/// Host x port probe matrix generated on demand. Keeps a full-subnet deep scan (up to 4094
/// hosts x 64 ports) from materializing hundreds of thousands of `PortTarget` structs up front.
struct PortTargetMatrix: RandomAccessCollection, Sendable {
    typealias Index = Int
    typealias Element = PortTarget

    let hosts: [UInt32]
    let ports: [Int]

    var startIndex: Int { 0 }
    var endIndex: Int { hosts.count * ports.count }

    subscript(position: Int) -> PortTarget {
        PortTarget(ipValue: hosts[position / ports.count], port: ports[position % ports.count])
    }
}

struct OpenPortResult: Hashable, Sendable {
    let ip: String
    let port: Int
    let latencyMS: Double
    let service: String

    var asOpenPort: OpenPort { OpenPort(port: port, service: service, latencyMS: latencyMS) }
}

enum PortScanPreset: String, CaseIterable, Identifiable, Sendable {
    case common
    case wellKnown
    case extended
    case full
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .common: L("常用", "Common")
        case .wellKnown: "1–1024"
        case .extended: "1–10000"
        case .full: L("全部端口", "All Ports")
        case .custom: L("自定义", "Custom")
        }
    }

    var subtitle: String {
        switch self {
        case .common: L("\(PortCatalog.topPorts(64).count) 个高频服务端口", "\(PortCatalog.topPorts(64).count) common service ports")
        case .wellKnown: L("系统与常见服务端口", "Well-known system and service ports")
        case .extended: L("覆盖绝大多数应用服务", "Covers most application services")
        case .full: L("完整扫描 65,535 个 TCP 端口", "Full scan of all 65,535 TCP ports")
        case .custom: L("端口或范围，例如 80,443,8000-8100", "Ports or ranges, e.g. 80,443,8000-8100")
        }
    }

    var symbolName: String {
        switch self {
        case .common: "star.fill"
        case .wellKnown: "number"
        case .extended: "square.stack.3d.up"
        case .full: "globe"
        case .custom: "slider.horizontal.3"
        }
    }

    func ports(customText: String) throws -> [Int] {
        switch self {
        case .common: return PortCatalog.topPorts(64)
        case .wellKnown: return Array(1...1024)
        case .extended: return Array(1...10000)
        case .full: return Array(1...65535)
        case .custom: return try PortListParser.parse(customText)
        }
    }
}

enum PortListParser {
    enum ParseError: LocalizedError, Equatable {
        case empty
        case invalidToken(String)
        case outOfRange(String)
        case emptyRange(String)

        var errorDescription: String? {
            switch self {
            case .empty: L("请输入端口号或端口范围", "Enter a port number or range")
            case .invalidToken(let token): L("无法识别的端口：\(token)", "Unrecognized port: \(token)")
            case .outOfRange(let token): L("端口必须在 1–65535 之间：\(token)", "Port must be between 1 and 65535: \(token)")
            case .emptyRange(let token): L("端口范围无效：\(token)", "Invalid port range: \(token)")
            }
        }
    }

    /// Accepts lists and ranges separated by commas, Chinese commas, semicolons or whitespace.
    /// Example: "80, 443, 8000-8010".
    static func parse(_ text: String) throws -> [Int] {
        let separators = CharacterSet(charactersIn: ",，;； \t\n\r")
        let tokens = text.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { throw ParseError.empty }
        var ports = Set<Int>()
        for token in tokens {
            if token.contains("-") {
                let parts = token.split(separator: "-", omittingEmptySubsequences: false)
                guard parts.count == 2, let lower = Int(parts[0]), let upper = Int(parts[1]) else {
                    throw ParseError.invalidToken(token)
                }
                guard lower >= 1, lower <= 65535, upper >= 1, upper <= 65535 else {
                    throw ParseError.outOfRange(token)
                }
                guard lower <= upper else { throw ParseError.emptyRange(token) }
                ports.formUnion(lower...upper)
            } else {
                guard let port = Int(token) else { throw ParseError.invalidToken(token) }
                guard (1...65535).contains(port) else { throw ParseError.outOfRange(token) }
                ports.insert(port)
            }
        }
        guard !ports.isEmpty else { throw ParseError.empty }
        return ports.sorted()
    }
}
