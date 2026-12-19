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
        serviceMap[port] ?? ""
    }

    static func bonjourTypeLabel(_ type: String) -> String {
        let key = type.lowercased()
        let mapping: [String: String] = [
            "_http._tcp": "HTTP 网页", "_https._tcp": "HTTPS 网页", "_ssh._tcp": "SSH 远程登录",
            "_sftp-ssh._tcp": "SFTP 文件传输", "_smb._tcp": "SMB 文件共享", "_afpovertcp._tcp": "AFP 文件共享",
            "_airplay._tcp": "AirPlay 投屏", "_raop._tcp": "AirPlay 音频", "_googlecast._tcp": "Google Cast",
            "_ipp._tcp": "IPP 打印", "_ipps._tcp": "IPPS 打印", "_printer._tcp": "LPD 打印",
            "_pdl-datastream._tcp": "打印数据流", "_homekit._tcp": "HomeKit 配件", "_hap._tcp": "HomeKit 配件",
            "_companion-link._tcp": "Apple 连续互通", "_device-info._tcp": "设备信息", "_workstation._tcp": "工作站",
            "_rfb._tcp": "屏幕共享 (VNC)", "_nfs._tcp": "NFS 文件共享", "_daap._tcp": "音乐共享",
            "_dacp._tcp": "遥控器服务", "_spotify-connect._tcp": "Spotify Connect", "_sonos._tcp": "Sonos",
            "_miot-central._tcp": "小米 IoT 中枢", "_trim_media._tcp": "媒体服务", "_matter._tcp": "Matter 智能家居",
            "_amzn-wplay._tcp": "Amazon 投屏", "_sleep-proxy._udp": "睡眠代理", "_rdlink._tcp": "远程桌面连接",
            "_apple-mobdev2._tcp": "Apple 移动设备", "_adisk._tcp": "Time Machine 磁盘",
            "_meshcop._udp": "Thread 边界路由器", "_esphomelib._tcp": "ESPHome", "_nut._tcp": "UPS 监控"
        ]
        if let label = mapping[key] { return label }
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
}

// MARK: - Port scanning

struct PortTarget: Hashable, Sendable {
    let ip: String
    let ipValue: UInt32
    let port: Int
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
        case .common: "常用"
        case .wellKnown: "1–1024"
        case .extended: "1–10000"
        case .full: "全部端口"
        case .custom: "自定义"
        }
    }

    var subtitle: String {
        switch self {
        case .common: "\(PortCatalog.topPorts(64).count) 个高频服务端口"
        case .wellKnown: "系统与常见服务端口"
        case .extended: "覆盖绝大多数应用服务"
        case .full: "完整扫描 65,535 个 TCP 端口"
        case .custom: "端口或范围，例如 80,443,8000-8100"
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
            case .empty: "请输入端口号或端口范围"
            case .invalidToken(let token): "无法识别的端口：\(token)"
            case .outOfRange(let token): "端口必须在 1–65535 之间：\(token)"
            case .emptyRange(let token): "端口范围无效：\(token)"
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
