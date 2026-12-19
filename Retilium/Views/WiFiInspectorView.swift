import SwiftUI
import AppKit

struct WiFiInspectorView: View {
    let network: WiFiNetwork?

    var body: some View {
        InspectorSidebarPanel {
            if let network {
                WiFiInspectorContent(network: network)
                    .id(network.id)
            } else {
                InspectorEmptyState(
                    symbol: "wifi",
                    title: L("选择一个网络", "Select a Network"),
                    message: L("扫描附近网络后，点击任意 Wi-Fi 卡片，在这里查看 BSSID、信道、频段、安全类型与信号详情。", "After scanning nearby networks, click any Wi-Fi card to inspect its BSSID, channel, band, security and signal details here."),
                    tint: Theme.blue
                )
            }
        }
    }
}

private struct WiFiInspectorContent: View {
    let network: WiFiNetwork

    private var signalColor: Color { Theme.signalColor(forRSSI: network.rssi) }
    private var score: Double { min(max(SignalQuality.score(forRSSI: network.rssi), 0), 1) }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                header
                factsRow
                networkSection
                signalSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.automatic)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(signalColor.opacity(0.14)).frame(width: 46, height: 46)
                Image(systemName: network.isOpen ? "wifi" : "lock.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(signalColor)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(network.ssid.isEmpty ? L("隐藏的网络", "Hidden Network") : network.ssid)
                    .font(.display(19, .bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if network.isConnected {
                        TagView(text: L("已连接", "Connected"), color: Theme.accent, icon: "checkmark")
                    }
                    TagView(text: network.security, color: network.isOpen ? Theme.amber : Theme.accent, icon: network.isOpen ? "lock.open.fill" : "lock.fill")
                    if let phy = network.phyMode {
                        TagView(text: phy, color: Theme.blue)
                    }
                }
                if let bssid = network.bssid {
                    Button {
                        copyToPasteboard(bssid.uppercased())
                    } label: {
                        HStack(spacing: 5) {
                            Text(bssid.uppercased())
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            Image(systemName: "doc.on.doc").font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(Theme.blue)
                    }
                    .buttonStyle(.plain)
                    .help(L("复制 BSSID", "Copy BSSID"))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var factsRow: some View {
        InspectorFactsRow {
            InspectorFact(value: "\(network.rssi)", unit: "dBm", label: L("信号强度", "RSSI"), color: signalColor)
            InspectorFactDivider()
            InspectorFact(value: SignalQuality.label(forRSSI: network.rssi), label: L("信号质量", "Quality"), color: signalColor)
            InspectorFactDivider()
            InspectorFact(value: network.channelNumber.map(String.init) ?? "—", label: L("信道", "Channel"), color: .primary)
            InspectorFactDivider()
            InspectorFact(value: network.band ?? "—", label: L("频段", "Band"), color: .primary)
        }
    }

    // MARK: Sections

    private var networkSection: some View {
        InspectorCard(title: L("网络信息", "Network Details"), symbol: "wifi", tint: Theme.blue) {
            VStack(spacing: 8) {
                InfoRow(
                    label: "SSID",
                    value: network.ssid.isEmpty ? "—" : network.ssid,
                    valueColor: network.ssid.isEmpty ? .secondary : .primary,
                    copyable: !network.ssid.isEmpty
                )
                if let bssid = network.bssid {
                    InfoRow(label: "BSSID", value: bssid.uppercased(), mono: true, valueColor: Theme.blue, copyable: true)
                } else {
                    InfoRow(label: "BSSID", value: "—", mono: true, valueColor: .secondary)
                }
                InfoRow(label: L("信道", "Channel"), value: network.channelNumber.map(String.init) ?? "—", mono: true)
                InfoRow(label: L("中心频率", "Center Frequency"), value: network.frequencyLabel ?? "—", mono: true, valueColor: network.frequencyLabel == nil ? .secondary : .primary)
                InfoRow(label: L("频段", "Band"), value: network.band ?? "—")
                InfoRow(label: L("信道宽度", "Channel Width"), value: network.channelWidth ?? "—", valueColor: network.channelWidth == nil ? .secondary : .primary)
                InfoRow(label: "PHY", value: network.phyMode ?? "—", valueColor: network.phyMode == nil ? .secondary : .primary)
                InfoRow(label: L("安全类型", "Security"), value: network.security)
                if let vendor = network.accessPointVendor {
                    InfoRow(label: L("接入点厂商", "AP Vendor"), value: vendor)
                }
                InfoRow(label: L("地区代码", "Country Code"), value: network.countryCode ?? "—", mono: true, valueColor: network.countryCode == nil ? .secondary : .primary)
                InfoRow(
                    label: L("信标间隔", "Beacon Interval"),
                    value: network.beaconInterval > 0 ? "\(network.beaconInterval) TU" : "—",
                    mono: true,
                    valueColor: network.beaconInterval > 0 ? .primary : .secondary
                )
                InfoRow(
                    label: L("网络模式", "Network Mode"),
                    value: network.isIBSS ? L("IBSS 自组网", "IBSS (Ad-Hoc)") : L("基础结构 (BSS)", "Infrastructure (BSS)")
                )
                InfoRow(
                    label: L("连接状态", "Status"),
                    value: network.isConnected ? L("当前已连接", "Connected") : L("未连接", "Not Connected"),
                    valueColor: network.isConnected ? Theme.accent : .secondary
                )
            }
        }
    }

    private var signalSection: some View {
        InspectorCard(title: L("信号信息", "Signal Details"), symbol: "wave.3.right", tint: signalColor, trailing: SignalQuality.label(forRSSI: network.rssi)) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(L("相对信号强度", "Relative Signal Strength"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((score * 100).rounded()))%")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(signalColor)
                    }
                    ProgressPill(progress: score, tint: signalColor)
                }
                VStack(spacing: 8) {
                    InfoRow(label: L("信号强度", "RSSI"), value: "\(network.rssi) dBm", mono: true, valueColor: signalColor)
                    if network.noise < 0 {
                        InfoRow(label: L("噪声", "Noise"), value: "\(network.noise) dBm", mono: true)
                        InfoRow(label: L("信噪比 SNR", "SNR"), value: "\(network.rssi - network.noise) dB", mono: true)
                    } else {
                        InfoRow(label: L("噪声", "Noise"), value: "—", mono: true, valueColor: .secondary)
                        InfoRow(label: L("信噪比 SNR", "SNR"), value: "—", mono: true, valueColor: .secondary)
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill").font(.system(size: 10.5)).foregroundStyle(Theme.blue)
                    Text(L("RSSI 越接近 0 dBm 表示信号越强。墙体、距离与设备天线都会影响读数。", "RSSI closer to 0 dBm means a stronger signal. Walls, distance and device antennas all affect the reading."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
