import Foundation

// MARK: - Signal helpers

enum SignalQuality {
    static func label(forRSSI rssi: Int) -> String {
        switch rssi {
        case (-50)...: "极佳"
        case (-60)...: "很好"
        case (-70)...: "良好"
        case (-80)...: "一般"
        case (-90)...: "较弱"
        default: "很弱"
        }
    }

    /// 0...1 normalized strength used for bars, gauges and sparkline coloring.
    static func score(forRSSI rssi: Int) -> Double {
        let normalized = Double(rssi + 100) / 70.0
        return min(max(normalized, 0), 1)
    }

    /// Number of filled bars (0...4) for the given scale.
    static func bars(forRSSI rssi: Int, bluetooth: Bool = false) -> Int {
        let thresholds = bluetooth ? [-56, -66, -76, -88] : [-55, -65, -75, -85]
        var count = 0
        for threshold in thresholds where rssi >= threshold { count += 1 }
        return count
    }
}

// MARK: - Wi-Fi

struct WiFiCurrent: Equatable, Sendable {
    var isPowerOn: Bool
    var interfaceName: String
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var noise: Int
    var channelNumber: Int?
    var band: String?
    var channelWidth: String?
    var phyMode: String?
    var transmitRate: Double
    var security: String
    var countryCode: String?
    var timestamp: Date

    var snr: Int { rssi - noise }
    var isAssociated: Bool { ssid != nil || rssi != 0 }
    var hasName: Bool { !(ssid ?? "").isEmpty }

    /// Ignores `timestamp` so unchanged readings from the periodic poll do not invalidate views.
    static func == (lhs: WiFiCurrent, rhs: WiFiCurrent) -> Bool {
        lhs.isPowerOn == rhs.isPowerOn
            && lhs.interfaceName == rhs.interfaceName
            && lhs.ssid == rhs.ssid
            && lhs.bssid == rhs.bssid
            && lhs.rssi == rhs.rssi
            && lhs.noise == rhs.noise
            && lhs.channelNumber == rhs.channelNumber
            && lhs.band == rhs.band
            && lhs.channelWidth == rhs.channelWidth
            && lhs.phyMode == rhs.phyMode
            && lhs.transmitRate == rhs.transmitRate
            && lhs.security == rhs.security
            && lhs.countryCode == rhs.countryCode
    }
}

struct WiFiNetwork: Identifiable, Hashable, Sendable {
    let ssid: String
    let bssid: String?
    let rssi: Int
    let noise: Int
    let channelNumber: Int?
    let band: String?
    let channelWidth: String?
    let phyMode: String?
    let security: String
    let isOpen: Bool
    let isConnected: Bool

    var id: String { "\(bssid ?? ssid)-\(channelNumber ?? 0)" }

    var channelLabel: String {
        guard let channelNumber else { return "未知信道" }
        if let band { return "信道 \(channelNumber) · \(band)" }
        return "信道 \(channelNumber)"
    }

    var bandGroup: String {
        band ?? "未知频段"
    }
}

struct RSSISample: Identifiable, Equatable, Sendable {
    let id = UUID()
    let date: Date
    let rssi: Int
}

// MARK: - Bluetooth

struct BLEDevice: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String?
    var rssi: Int
    var txPower: Int?
    var manufacturerID: Int?
    var manufacturerDataHex: String
    var serviceUUIDs: [String]
    var isConnectable: Bool
    var firstSeen: Date
    var lastSeen: Date
    var advertisementCount: Int

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
        return "未命名设备"
    }

    var isUnnamed: Bool {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var manufacturerName: String? {
        guard let manufacturerID else { return nil }
        return BluetoothCatalog.companyName(id: manufacturerID)
    }

    var companyLabel: String {
        if let manufacturerName { return manufacturerName }
        if let manufacturerID { return String(format: "厂商 ID 0x%04X", manufacturerID) }
        return "未广播厂商信息"
    }

    var serviceNames: [String] {
        serviceUUIDs.map { BluetoothCatalog.serviceName(uuid: $0) }
    }

    var shortIdentifier: String {
        id.uuidString.prefix(8).description
    }

    /// Rough, RSSI-only estimate based on the advertised TX power at 1 m.
    /// Walls and antenna orientation make this indicative at best.
    var estimatedDistanceMeters: Double? {
        guard let txPower else { return nil }
        let exponent = Double(txPower - rssi) / 20.0
        let meters = pow(10.0, exponent)
        guard meters.isFinite, meters > 0 else { return nil }
        return min(meters, 100)
    }
}

enum BluetoothAvailability: Equatable, Sendable {
    case idle
    case unknown
    case poweredOn
    case poweredOff
    case unauthorized
    case unsupported
    case resetting

    var title: String {
        switch self {
        case .idle: "尚未扫描"
        case .unknown: "正在初始化蓝牙…"
        case .poweredOn: "蓝牙已就绪"
        case .poweredOff: "蓝牙已关闭"
        case .unauthorized: "未授权访问蓝牙"
        case .unsupported: "此设备不支持低功耗蓝牙"
        case .resetting: "蓝牙正在重置…"
        }
    }

    var detail: String {
        switch self {
        case .idle: "打开蓝牙扫描页面后开始监听附近的低功耗蓝牙广播。"
        case .unknown: "正在等待系统蓝牙服务响应。"
        case .poweredOn: "持续监听附近的低功耗蓝牙（BLE）广播。"
        case .poweredOff: "请在“系统设置 › 蓝牙”中打开蓝牙，然后重新扫描。"
        case .unauthorized: "请在“系统设置 › 隐私与安全性 › 蓝牙”中允许 Retilium 使用蓝牙。"
        case .unsupported: "当前 Mac 没有可用的低功耗蓝牙控制器。"
        case .resetting: "蓝牙控制器正在重置，稍后会自动恢复。"
        }
    }

    var symbolName: String {
        switch self {
        case .idle: "dot.radiowaves.left.and.right"
        case .unknown, .resetting: "arrow.triangle.2.circlepath"
        case .poweredOn: "dot.radiowaves.left.and.right"
        case .poweredOff: "bolt.horizontal.circle"
        case .unauthorized: "lock.trianglebadge.exclamationmark"
        case .unsupported: "exclamationmark.triangle"
        }
    }

    var canScan: Bool { self == .poweredOn }
}

enum BluetoothCatalog {
    private static let companies: [Int: String] = [
        0x0000: "Ericsson", 0x0001: "Ericsson", 0x0002: "Intel", 0x0006: "Microsoft",
        0x000A: "CSR", 0x000D: "Texas Instruments", 0x000F: "Broadcom", 0x001D: "Cortina Systems",
        0x004C: "Apple", 0x0059: "Nordic Semiconductor", 0x0075: "Samsung", 0x0087: "Garmin",
        0x00D2: "Dialog Semiconductor", 0x00E0: "Google", 0x0131: "Tile", 0x0157: "Xiaomi",
        0x0171: "Amazon", 0x027D: "Huawei", 0x038F: "Xiaomi", 0x0499: "Ruuvi Innovations",
        0x05F1: "Meta Platforms", 0x06A3: "Sonos", 0x089A: "Microsoft", 0x0969: "Huawei",
        0x0A9E: "Espressif", 0x0D53: "Samsung", 0x0F66: "Huawei", 0x118C: "Xiaomi"
    ]

    private static let services: [String: String] = [
        "1800": "通用访问", "1801": "通用属性", "1802": "即时警报", "1803": "链路丢失",
        "1804": "发射功率", "1805": "当前时间", "1807": "夏令时变更", "1808": "血糖",
        "1809": "体温计", "180A": "设备信息", "180D": "心率", "180E": "电话警报状态",
        "180F": "电池", "1810": "血压", "1811": "警报通知", "1812": "人机接口 (HID)",
        "1813": "扫描参数", "1814": "跑步速度与步频", "1815": "自动化 IO", "1816": "骑行速度与踏频",
        "1818": "骑行功率", "1819": "定位与导航", "181A": "环境传感", "181B": "身体成分",
        "181C": "用户数据", "181D": "体重秤", "181E": "绑定管理", "181F": "连续血糖监测",
        "1820": "互联网协议支持", "1821": "室内定位", "1822": "脉搏血氧仪", "1823": "HTTP 代理",
        "1824": "传输发现", "1825": "对象传输", "1826": "健身设备", "1827": "Mesh 代理",
        "183E": "物理活动监测", "1840": "音频输入控制", "1843": "音频流控制", "1844": "音量控制",
        "1848": "媒体控制", "184C": "通用媒体控制", "FE9F": "Google Fast Pair",
        "FEAA": "Eddystone", "FEED": "Tile", "FD6F": "Exposure Notification",
        "FDF0": "Apple 附近", "FDF1": "Apple 附近", "FDF2": "Apple 附近", "FDF3": "Apple 附近",
        "FDF4": "Apple 附近", "FDF5": "Apple 附近", "FDF6": "Apple 附近"
    ]

    static func companyName(id: Int) -> String? {
        companies[id]
    }

    static func serviceName(uuid: String) -> String {
        let upper = uuid.uppercased()
        let short: String
        if upper.hasPrefix("0000") && upper.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            short = String(upper.dropFirst(4).prefix(4))
        } else if upper.hasPrefix("0000") && upper.hasSuffix("-0000-1000-8000-00805f9b34fb") {
            short = String(upper.dropFirst(4).prefix(4))
        } else {
            short = upper
        }
        if let name = services[short] { return "\(name) (0x\(short))" }
        if short.count > 8 { return "自定义 \(short.prefix(8))" }
        return "服务 0x\(short)"
    }
}
