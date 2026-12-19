import Foundation

// MARK: - Signal helpers

enum SignalQuality {
    static func label(forRSSI rssi: Int) -> String {
        switch rssi {
        case (-50)...: L("极佳", "Excellent")
        case (-60)...: L("很好", "Very Good")
        case (-70)...: L("良好", "Good")
        case (-80)...: L("一般", "Fair")
        case (-90)...: L("较弱", "Weak")
        default: L("很弱", "Very Weak")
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

enum WiFiChannelInfo {
    /// Maps a Wi-Fi channel number and band to its center frequency in MHz.
    static func frequencyMHz(channel: Int?, band: String?) -> Int? {
        guard let channel, let band else { return nil }
        if band.hasPrefix("2.4") {
            return channel == 14 ? 2484 : 2407 + channel * 5
        }
        if band.hasPrefix("5") {
            return 5000 + channel * 5
        }
        if band.hasPrefix("6") {
            return 5950 + channel * 5
        }
        return nil
    }
}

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
    var hardwareAddress: String? = nil
    var transmitPowerMW: Int = 0
    var interfaceMode: String = "—"
    var serviceActive: Bool = false
    var supportedChannelCount: Int = 0

    var snr: Int { rssi - noise }
    var isAssociated: Bool { ssid != nil || rssi != 0 }
    var hasName: Bool { !(ssid ?? "").isEmpty }
    var frequencyMHz: Int? { WiFiChannelInfo.frequencyMHz(channel: channelNumber, band: band) }
    var transmitPowerDBm: Double? {
        guard transmitPowerMW > 0 else { return nil }
        return 10 * log10(Double(transmitPowerMW))
    }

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
            && lhs.hardwareAddress == rhs.hardwareAddress
            && lhs.transmitPowerMW == rhs.transmitPowerMW
            && lhs.interfaceMode == rhs.interfaceMode
            && lhs.serviceActive == rhs.serviceActive
            && lhs.supportedChannelCount == rhs.supportedChannelCount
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
    var countryCode: String? = nil
    var beaconInterval: Int = 0
    var isIBSS: Bool = false

    var id: String { "\(bssid ?? ssid)-\(channelNumber ?? 0)" }
    var frequencyMHz: Int? { WiFiChannelInfo.frequencyMHz(channel: channelNumber, band: band) }
    var frequencyLabel: String? { frequencyMHz.map { "\($0) MHz" } }
    var accessPointVendor: String? {
        guard let bssid else { return nil }
        return OUIStore.vendor(forMAC: bssid)
    }

    var channelLabel: String {
        guard let channelNumber else { return L("未知信道", "Unknown channel") }
        if let band { return L("信道 \(channelNumber) · \(band)", "Channel \(channelNumber) · \(band)") }
        return L("信道 \(channelNumber)", "Channel \(channelNumber)")
    }

    var bandGroup: String {
        band ?? L("未知频段", "Unknown band")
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
    var localName: String? = nil
    var serviceDataHex: [String: String] = [:]
    var solicitedServiceUUIDs: [String] = []
    var rssiSum: Int = 0
    var rssiMin: Int? = nil
    var rssiMax: Int? = nil
    /// User-assigned alias persisted in `UserDefaults` (`settings.bluetooth.names`), keyed by UUID.
    var customName: String? = nil

    var displayName: String {
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customName
        }
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
        return L("未命名设备", "Unnamed Device")
    }

    var isUnnamed: Bool {
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var manufacturerName: String? {
        guard let manufacturerID else { return nil }
        return BluetoothCatalog.companyName(id: manufacturerID)
    }

    var companyLabel: String {
        if let manufacturerName { return manufacturerName }
        if let manufacturerID {
            return L(String(format: "厂商 ID 0x%04X", manufacturerID), String(format: "Company ID 0x%04X", manufacturerID))
        }
        return L("未广播厂商信息", "No manufacturer data")
    }

    var serviceNames: [String] {
        serviceUUIDs.map { BluetoothCatalog.serviceName(uuid: $0) }
    }

    var shortIdentifier: String {
        id.uuidString.prefix(8).description
    }

    var symbolName: String {
        let lowered = displayName.lowercased()
        if lowered.contains("airpods") { return "airpods" }
        if lowered.contains("watch") { return "applewatch" }
        if lowered.contains("iphone") { return "iphone" }
        if lowered.contains("ipad") { return "ipad" }
        if lowered.contains("macbook") || lowered.contains("mac ") || lowered.contains("laptop") { return "laptopcomputer" }
        if lowered.contains("tv") { return "tv" }
        return "dot.radiowaves.left.and.right"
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

    var averageRSSI: Int? {
        guard advertisementCount > 0, rssiSum != 0 else { return nil }
        return Int((Double(rssiSum) / Double(advertisementCount)).rounded())
    }

    var rssiRangeText: String? {
        guard let rssiMin, let rssiMax else { return nil }
        return "\(rssiMin) ~ \(rssiMax) dBm"
    }

    /// Average advertisements per second over the observation window.
    var advertisementRatePerSecond: Double? {
        let interval = lastSeen.timeIntervalSince(firstSeen)
        guard advertisementCount > 1, interval > 0.25 else { return nil }
        return Double(advertisementCount - 1) / interval
    }

    var averageAdvertisementIntervalMS: Double? {
        guard let rate = advertisementRatePerSecond, rate > 0 else { return nil }
        return 1000 / rate
    }

    var manufacturerDataByteCount: Int {
        manufacturerDataHex.split(separator: " ").count
    }

    /// Manufacturer payload after the 2-byte little-endian Company Identifier.
    var manufacturerPayloadHex: String {
        let parts = manufacturerDataHex.split(separator: " ")
        guard parts.count > 2 else { return "" }
        return parts.dropFirst(2).joined(separator: " ")
    }

    var serviceDataRows: [(uuid: String, hex: String)] {
        serviceDataHex.keys.sorted().map { ($0, serviceDataHex[$0] ?? "") }
    }
}

/// Filter state for the Bluetooth device list: unnamed devices, connectable devices, vendor and
/// advertised service UUID.
struct BLEDeviceFilter: Equatable, Sendable {
    var hideUnnamed = false
    var onlyConnectable = false
    var vendor = ""
    var serviceUUID = ""

    var isActive: Bool {
        hideUnnamed || onlyConnectable || !vendor.isEmpty || !serviceUUID.isEmpty
    }

    func matches(_ device: BLEDevice) -> Bool {
        if hideUnnamed, device.isUnnamed { return false }
        if onlyConnectable, !device.isConnectable { return false }
        if !vendor.isEmpty, device.manufacturerName != vendor { return false }
        if !serviceUUID.isEmpty, !device.serviceUUIDs.contains(serviceUUID) { return false }
        return true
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
        case .idle: L("尚未扫描", "Not Scanned")
        case .unknown: L("正在初始化蓝牙…", "Initializing Bluetooth…")
        case .poweredOn: L("蓝牙已就绪", "Bluetooth Ready")
        case .poweredOff: L("蓝牙已关闭", "Bluetooth Off")
        case .unauthorized: L("未授权访问蓝牙", "Bluetooth Not Authorized")
        case .unsupported: L("此设备不支持低功耗蓝牙", "Bluetooth LE Unsupported")
        case .resetting: L("蓝牙正在重置…", "Bluetooth Resetting…")
        }
    }

    var detail: String {
        switch self {
        case .idle: L("打开蓝牙扫描页面后开始监听附近的低功耗蓝牙广播。", "Open the Bluetooth page to start listening for nearby Bluetooth Low Energy advertisements.")
        case .unknown: L("正在等待系统蓝牙服务响应。", "Waiting for the system Bluetooth service.")
        case .poweredOn: L("持续监听附近的低功耗蓝牙（BLE）广播。", "Continuously listening for nearby Bluetooth Low Energy (BLE) advertisements.")
        case .poweredOff: L("请在“系统设置 › 蓝牙”中打开蓝牙，然后重新扫描。", "Turn on Bluetooth in System Settings › Bluetooth, then scan again.")
        case .unauthorized: L("请在“系统设置 › 隐私与安全性 › 蓝牙”中允许 Retilium 使用蓝牙。", "Allow Retilium to use Bluetooth in System Settings › Privacy & Security › Bluetooth.")
        case .unsupported: L("当前 Mac 没有可用的低功耗蓝牙控制器。", "This Mac has no available Bluetooth Low Energy controller.")
        case .resetting: L("蓝牙控制器正在重置，稍后会自动恢复。", "The Bluetooth controller is resetting and will recover shortly.")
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

    private static let servicesEnglish: [String: String] = [
        "1800": "Generic Access", "1801": "Generic Attribute", "1802": "Immediate Alert", "1803": "Link Loss",
        "1804": "Tx Power", "1805": "Current Time", "1807": "Daylight Saving Time", "1808": "Glucose",
        "1809": "Health Thermometer", "180A": "Device Information", "180D": "Heart Rate", "180E": "Phone Alert Status",
        "180F": "Battery", "1810": "Blood Pressure", "1811": "Alert Notification", "1812": "Human Interface Device (HID)",
        "1813": "Scan Parameters", "1814": "Running Speed and Cadence", "1815": "Automation IO", "1816": "Cycling Speed and Cadence",
        "1818": "Cycling Power", "1819": "Location and Navigation", "181A": "Environmental Sensing", "181B": "Body Composition",
        "181C": "User Data", "181D": "Weight Scale", "181E": "Bond Management", "181F": "Continuous Glucose Monitoring",
        "1820": "Internet Protocol Support", "1821": "Indoor Positioning", "1822": "Pulse Oximeter", "1823": "HTTP Proxy",
        "1824": "Transport Discovery", "1825": "Object Transfer", "1826": "Fitness Machine", "1827": "Mesh Proxy",
        "183E": "Physical Activity Monitor", "1840": "Audio Input Control", "1843": "Audio Stream Control", "1844": "Volume Control",
        "1848": "Media Control", "184C": "Generic Media Control", "FE9F": "Google Fast Pair",
        "FEAA": "Eddystone", "FEED": "Tile", "FD6F": "Exposure Notification",
        "FDF0": "Apple Nearby", "FDF1": "Apple Nearby", "FDF2": "Apple Nearby", "FDF3": "Apple Nearby",
        "FDF4": "Apple Nearby", "FDF5": "Apple Nearby", "FDF6": "Apple Nearby"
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
        if let name = services[short] {
            return "\(L(name, servicesEnglish[short] ?? name)) (0x\(short))"
        }
        if short.count > 8 { return L("自定义 \(short.prefix(8))", "Custom \(short.prefix(8))") }
        return L("服务 0x\(short)", "Service 0x\(short)")
    }
}
