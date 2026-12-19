import Foundation
import CoreWLAN

enum WiFiServiceError: LocalizedError {
    case noInterface
    case poweredOff
    case scanFailed(String)

    var errorDescription: String? {
        switch self {
        case .noInterface: L("未找到 Wi-Fi 网卡", "No Wi-Fi interface found")
        case .poweredOff: L("Wi-Fi 当前已关闭", "Wi-Fi is turned off")
        case .scanFailed(let message): L("Wi-Fi 扫描失败：\(message)", "Wi-Fi scan failed: \(message)")
        }
    }
}

struct WiFiScanOutput: Sendable {
    let networks: [WiFiNetwork]
    let current: WiFiCurrent?
    let rawNetworkCount: Int
    let unnamedNetworkCount: Int
}

/// CoreWLAN wrapper. Reading SSID/BSSID and scanning nearby networks requires Location authorization
/// on modern macOS; RSSI, channel and link rate remain available even when names are redacted.
enum WiFiService {
    static func current() -> WiFiCurrent? {
        guard let interface = CWWiFiClient.shared().interface() else { return nil }
        return snapshot(of: interface)
    }

    static func currentAsync() async -> WiFiCurrent? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: current())
            }
        }
    }

    static func scanNearby() async throws -> WiFiScanOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try scanNearbySync())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func scanNearbySync() throws -> WiFiScanOutput {
        guard let interface = CWWiFiClient.shared().interface() else {
            throw WiFiServiceError.noInterface
        }
        guard interface.powerOn() else {
            throw WiFiServiceError.poweredOff
        }
        let currentSnapshot = snapshot(of: interface)
        let rawNetworks: Set<CWNetwork>
        do {
            rawNetworks = try interface.scanForNetworks(withSSID: nil, includeHidden: true)
        } catch {
            throw WiFiServiceError.scanFailed(error.localizedDescription)
        }

        var networks: [WiFiNetwork] = []
        var unnamed = 0
        var seen = Set<String>()
        let currentBSSID = currentSnapshot.bssid?.lowercased()
        let currentSSID = currentSnapshot.ssid

        for network in rawNetworks {
            let rawSSID: String? = network.ssid
            guard let ssid = rawSSID, !ssid.isEmpty else {
                unnamed += 1
                continue
            }
            let rawBSSID: String? = network.bssid
            let bssid = rawBSSID?.lowercased()
            let rssi = network.rssiValue
            let channel = network.wlanChannel
            let channelNumber = channel?.channelNumber
            let key = "\(bssid ?? ssid)-\(channelNumber ?? 0)"
            guard seen.insert(key).inserted else { continue }

            var connected = false
            if let currentBSSID, let bssid {
                connected = currentBSSID == bssid
            } else if let currentSSID, currentBSSID == nil {
                connected = currentSSID == ssid
            }

            let security = securityLabel(for: network)
            networks.append(WiFiNetwork(
                ssid: ssid,
                bssid: bssid,
                rssi: rssi,
                noise: network.noiseMeasurement,
                channelNumber: channelNumber,
                band: channel.map { bandLabel($0.channelBand) },
                channelWidth: channel.map { widthLabel($0.channelWidth) },
                phyMode: phyModeLabel(for: network),
                security: security,
                isOpen: security == L("开放", "Open"),
                isConnected: connected,
                countryCode: network.countryCode?.uppercased(),
                beaconInterval: network.beaconInterval,
                isIBSS: network.ibss
            ))
        }
        networks.sort { lhs, rhs in
            if lhs.rssi != rhs.rssi { return lhs.rssi > rhs.rssi }
            return lhs.ssid.localizedStandardCompare(rhs.ssid) == .orderedAscending
        }
        return WiFiScanOutput(
            networks: networks,
            current: snapshot(of: interface),
            rawNetworkCount: rawNetworks.count,
            unnamedNetworkCount: unnamed
        )
    }

    // MARK: Mapping helpers

    private static func snapshot(of interface: CWInterface) -> WiFiCurrent {
        let powerOn = interface.powerOn()
        let name: String = interface.interfaceName ?? "Wi-Fi"
        let hardwareAddress = interface.hardwareAddress()?.uppercased()
        let mode = interfaceModeLabel(interface.interfaceMode())
        let active = interface.serviceActive()
        let supportedChannels = interface.supportedWLANChannels()?.count ?? 0
        guard powerOn else {
            return WiFiCurrent(
                isPowerOn: false, interfaceName: name, ssid: nil, bssid: nil, rssi: 0, noise: 0,
                channelNumber: nil, band: nil, channelWidth: nil, phyMode: nil, transmitRate: 0,
                security: "—", countryCode: nil, timestamp: Date(),
                hardwareAddress: hardwareAddress, transmitPowerMW: 0, interfaceMode: mode,
                serviceActive: active, supportedChannelCount: supportedChannels
            )
        }
        let channel = interface.wlanChannel()
        let rawSSID: String? = interface.ssid()
        let rawBSSID: String? = interface.bssid()
        let ssid = (rawSSID?.isEmpty ?? true) ? nil : rawSSID
        let bssid = (rawBSSID?.isEmpty ?? true) ? nil : rawBSSID
        return WiFiCurrent(
            isPowerOn: true,
            interfaceName: name,
            ssid: ssid,
            bssid: bssid,
            rssi: interface.rssiValue(),
            noise: interface.noiseMeasurement(),
            channelNumber: channel?.channelNumber,
            band: channel.map { bandLabel($0.channelBand) },
            channelWidth: channel.map { widthLabel($0.channelWidth) },
            phyMode: phyModeLabel(interface.activePHYMode().rawValue),
            transmitRate: interface.transmitRate(),
            security: securityLabel(interface.security().rawValue),
            countryCode: interface.countryCode(),
            timestamp: Date(),
            hardwareAddress: hardwareAddress,
            transmitPowerMW: interface.transmitPower(),
            interfaceMode: mode,
            serviceActive: active,
            supportedChannelCount: supportedChannels
        )
    }

    static func interfaceModeLabel(_ mode: CWInterfaceMode) -> String {
        switch mode.rawValue {
        case 1: return L("基础结构站点", "Infrastructure Station")
        case 2: return L("IBSS 自组网", "IBSS (Ad-Hoc)")
        case 3: return L("Host AP 热点", "Host AP")
        default: return L("未参与网络", "Not Participating")
        }
    }

    static func bandLabel(_ band: CWChannelBand) -> String {
        switch band.rawValue {
        case 1: "2.4 GHz"
        case 2: "5 GHz"
        case 3: "6 GHz"
        default: L("未知频段", "Unknown band")
        }
    }

    static func widthLabel(_ width: CWChannelWidth) -> String {
        switch width.rawValue {
        case 1: "20 MHz"
        case 2: "40 MHz"
        case 3: "80 MHz"
        case 4: "160 MHz"
        default: L("未知带宽", "Unknown width")
        }
    }

    static func phyModeLabel(for network: CWNetwork) -> String? {
        for raw in [7, 6, 5, 4, 3, 2, 1] {
            if let mode = CWPHYMode(rawValue: raw), network.supportsPHYMode(mode) {
                return phyModeLabel(raw)
            }
        }
        return nil
    }

    static func phyModeLabel(_ raw: Int) -> String? {
        switch raw {
        case 7: "Wi-Fi 7 · 802.11be"
        case 6: "Wi-Fi 6 · 802.11ax"
        case 5: "Wi-Fi 5 · 802.11ac"
        case 4: "Wi-Fi 4 · 802.11n"
        case 3: "802.11g"
        case 2: "802.11b"
        case 1: "802.11a"
        default: nil
        }
    }

    static func securityLabel(for network: CWNetwork) -> String {
        let candidates: [(Int, String)] = [
            (12, L("WPA3 企业", "WPA3 Enterprise")), (11, "WPA3"), (13, L("WPA3 过渡", "WPA3 Transition")),
            (10, L("WPA2/3 企业", "WPA2/3 Enterprise")), (9, L("WPA2 企业", "WPA2 Enterprise")),
            (5, "WPA2/3"), (4, "WPA2"), (8, L("WPA 企业", "WPA Enterprise")), (7, L("WPA 企业", "WPA Enterprise")),
            (3, L("WPA 混合", "WPA Mixed")), (2, "WPA"),
            (14, "OWE"), (15, L("OWE 过渡", "OWE Transition")), (6, L("动态 WEP", "Dynamic WEP")), (1, "WEP")
        ]
        for (raw, label) in candidates {
            if let security = CWSecurity(rawValue: raw), network.supportsSecurity(security) {
                return label
            }
        }
        if let none = CWSecurity(rawValue: 0), network.supportsSecurity(none) {
            return L("开放", "Open")
        }
        return L("未知", "Unknown")
    }

    static func securityLabel(_ raw: Int) -> String {
        switch raw {
        case 0: L("开放", "Open")
        case 1: "WEP"
        case 2, 3: "WPA"
        case 4: "WPA2"
        case 5: "WPA2/WPA3"
        case 6: L("动态 WEP", "Dynamic WEP")
        case 7, 8: L("WPA 企业", "WPA Enterprise")
        case 9: L("WPA2 企业", "WPA2 Enterprise")
        case 10: L("WPA2/WPA3 企业", "WPA2/WPA3 Enterprise")
        case 11: "WPA3"
        case 12: L("WPA3 企业", "WPA3 Enterprise")
        case 13: L("WPA3 过渡", "WPA3 Transition")
        case 14, 15: "OWE"
        default: L("未知", "Unknown")
        }
    }
}
