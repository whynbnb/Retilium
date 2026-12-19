import Foundation

/// Compact summary used by App Intents (Shortcuts / Spotlight) for status and quick LAN scans.
struct QuickNetworkSummary: Sendable, Equatable {
    var localIP: String? = nil
    var interfaceName: String? = nil
    var gateway: String? = nil
    var wifiSSID: String? = nil
    var wifiRSSI: Int? = nil
    var wifiConnected: Bool = false
    var subnet: String? = nil
    /// Remote devices discovered by a scan (nil for a status-only summary).
    var deviceCount: Int? = nil
    var localDeviceCount: Int? = nil
    var openPortCount: Int? = nil
    var deviceNames: [String] = []
    var error: String? = nil

    var statusDialogText: String {
        if let error { return error }
        var parts: [String] = []
        if let localIP {
            let suffix = interfaceName.map { L("（\($0)）", " (\($0))") } ?? ""
            parts.append(L("本机 IP \(localIP)\(suffix)", "Local IP \(localIP)\(suffix)"))
        }
        if let gateway, !gateway.isEmpty {
            parts.append(L("网关 \(gateway)", "gateway \(gateway)"))
        }
        if wifiConnected {
            if let wifiSSID, !wifiSSID.isEmpty {
                let rssi = wifiRSSI.map { " · \($0) dBm" } ?? ""
                parts.append("Wi-Fi \(wifiSSID)\(rssi)")
            } else {
                parts.append(L("Wi-Fi 已连接", "Wi-Fi connected"))
            }
        } else {
            parts.append(L("未连接 Wi-Fi", "Wi-Fi not connected"))
        }
        guard !parts.isEmpty else {
            return L("未检测到网络连接。", "No network connection detected.")
        }
        return parts.joined(separator: L("；", "; ")) + L("。", ".")
    }

    var scanDialogText: String {
        if let error { return error }
        let count = deviceCount ?? 0
        let network = subnet ?? "—"
        var text = L("局域网扫描完成：在 \(network) 发现 \(count) 台设备", "LAN scan complete: \(count) devices on \(network)")
        if let localDeviceCount, localDeviceCount > 0 {
            text += L("（另有本机 \(localDeviceCount) 个地址）", " (+\(localDeviceCount) local addresses)")
        }
        if let openPortCount {
            text += L("，开放端口 \(openPortCount) 个", ", \(openPortCount) open ports")
        }
        text += L("。", ".")
        if !deviceNames.isEmpty {
            let joined = deviceNames.joined(separator: L("、", ", "))
            let more = count > deviceNames.count ? L(" 等", " …") : ""
            text += L("设备：\(joined)\(more)。", "Devices: \(joined)\(more).")
        }
        return text
    }
}

/// Headless network actions shared by App Intents (they run without opening the main window).
enum QuickActionsService {
    static func networkStatus() async -> QuickNetworkSummary {
        let snapshot = await NetworkInfoService.load()
        let wifi = await WiFiService.currentAsync()
        return statusSummary(snapshot: snapshot, wifi: wifi)
    }

    /// Runs a quick scan on the first supported LAN interface and summarises the result.
    static func scanLAN(profile: ScanProfile = .quick) async -> QuickNetworkSummary {
        let snapshot = await NetworkInfoService.load()
        let wifi = await WiFiService.currentAsync()
        var summary = statusSummary(snapshot: snapshot, wifi: wifi)
        guard let interface = snapshot.lanInterfaces().first(where: \.isSupported) else {
            summary.error = L("没有可扫描的局域网接口（需要 /20 或更小的 IPv4 子网）。", "No scannable LAN interface (an IPv4 subnet of /20 or smaller is required).")
            return summary
        }
        let hostname = NetworkInfoService.localBonjourHostName()
        let identification = DeviceIdentification.localMachineIdentification()
        let localHosts = snapshot.interfaces
            .filter { $0.isUp && $0.isRunning && !$0.isLoopback && !$0.isPointToPoint }
            .flatMap { iface in
                iface.ipv4.map { network in
                    LocalHostInfo(
                        ip: network.addressString,
                        macAddress: iface.macAddress,
                        interfaceName: iface.name,
                        interfaceDisplayName: iface.displayName,
                        hostname: hostname,
                        identification: identification
                    )
                }
            }
        let result = await LANScanner.scan(
            interface: interface,
            profile: profile,
            localIPs: snapshot.localIPv4Addresses,
            localHosts: localHosts,
            cancellation: ScanCancellation(),
            onProgress: { _ in }
        )
        let remote = result.devices.filter { !$0.isLocal }
        summary.subnet = "\(interface.network.networkString)/\(interface.network.prefixLength)"
        summary.deviceCount = remote.count
        summary.localDeviceCount = result.devices.count - remote.count
        summary.openPortCount = remote.reduce(0) { $0 + $1.openPorts.count }
        summary.deviceNames = remote
            .sorted { (IPv4.parse($0.ip) ?? 0) < (IPv4.parse($1.ip) ?? 0) }
            .prefix(5)
            .map(\.displayName)
        return summary
    }

    private static func statusSummary(snapshot: NetworkSnapshot, wifi: WiFiCurrent?) -> QuickNetworkSummary {
        var summary = QuickNetworkSummary()
        if let primary = snapshot.primaryInterface {
            summary.localIP = primary.primaryIPv4?.addressString
            summary.interfaceName = primary.kindLabel
        }
        summary.gateway = snapshot.defaultGateway
        if let wifi {
            summary.wifiConnected = wifi.isPowerOn && wifi.isAssociated
            summary.wifiSSID = wifi.ssid
            summary.wifiRSSI = wifi.rssi < 0 ? wifi.rssi : nil
        }
        return summary
    }
}
