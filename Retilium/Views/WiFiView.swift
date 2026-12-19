import SwiftUI

struct WiFiView: View {
    @Environment(WiFiViewModel.self) private var model
    @State private var bandFilter = "全部"

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Wi-Fi 信号", subtitle: "实时监测当前无线连接信号，并扫描附近网络的信道、频段与安全类型。", symbol: AppSection.wifi.symbol) {
                    HStack(spacing: 9) {
                        Button {
                            Task { await model.refreshCurrent() }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())

                        Button {
                            model.scanNearby()
                        } label: {
                            if model.isScanningNearby {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("正在扫描…")
                                }
                            } else {
                                Label("扫描附近网络", systemImage: "wifi")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.blue))
                        .disabled(model.isScanningNearby || model.current?.isPowerOn == false)
                        .help("调用 CoreWLAN 扫描周围的 Wi-Fi 网络（通常需要 2–5 秒）")
                    }
                }

                permissionBanner
                heroSection
                nearbySection
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: 1320, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .task {
            model.requestLocationPermission()
            if ProcessInfo.processInfo.environment["RETILIUM_SCAN_NEARBY"] == "1", !model.hasScannedNearby, !model.isScanningNearby {
                model.scanNearby()
            }
            while !Task.isCancelled {
                await model.refreshCurrent()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
            }
        }
    }

    // MARK: Permission banner

    @ViewBuilder
    private var permissionBanner: some View {
        if model.current == nil {
            EmptyView()
        } else if model.locationStatus == .notDetermined {
            bannerCard(
                symbol: "location.fill", tint: Theme.amber,
                title: "需要位置权限来读取 Wi-Fi 名称",
                message: "macOS 要求应用获得“位置”授权后，才允许读取当前网络名称（SSID / BSSID）并扫描附近网络。信号强度、信道与速率不受影响。",
                buttonTitle: "允许访问位置"
            ) {
                model.requestLocationPermission()
            }
        } else if model.isLocationDenied {
            bannerCard(
                symbol: "location.slash.fill", tint: Theme.rose,
                title: "位置权限已关闭，Wi-Fi 名称与附近网络被系统隐藏",
                message: "Retilium 仍可显示当前连接的 RSSI、噪声、信道与协商速率。如需查看网络名称，请在“系统设置 › 隐私与安全性 › 定位服务”中允许 Retilium。",
                buttonTitle: "打开系统设置"
            ) {
                openLocationPrivacySettings()
            }
        }
    }

    private func bannerCard(symbol: String, tint: Color, title: String, message: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            IconBubble(symbol: symbol, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(message).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Button(buttonTitle, action: action)
                .buttonStyle(SecondaryButtonStyle(compact: true, tint: tint))
                .fixedSize()
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(tint.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(tint.opacity(0.20), lineWidth: 1))
    }

    // MARK: Current connection hero

    @ViewBuilder
    private var heroSection: some View {
        if let current = model.current {
            if !current.isPowerOn {
                wifiOffHero(current)
            } else if current.isAssociated {
                WifiCurrentHero(current: current, history: model.history, isLocationAuthorized: model.isLocationAuthorized) {
                    if model.isLocationDenied {
                        openLocationPrivacySettings()
                    } else {
                        model.requestLocationPermission()
                    }
                }
            } else {
                wifiDisconnectedHero(current)
            }
        } else {
            HeroCard(padding: 24) {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("正在读取 Wi-Fi 状态…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.8))
                    Spacer()
                }
                .frame(height: 90)
            }
        }
    }

    private func wifiOffHero(_ current: WiFiCurrent) -> some View {
        HeroCard(gradient: Theme.wifiGradient, padding: 24) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.08)).frame(width: 92, height: 92)
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Wi-Fi 已关闭").font(.rounded(23, .bold)).foregroundStyle(.white)
                    Text("无线网卡 \(current.interfaceName) 当前处于关闭状态。打开 Wi-Fi 后即可查看实时信号、信道与附近网络。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        openWiFiSettings()
                    } label: {
                        Label("打开 Wi-Fi 设置", systemImage: "gearshape")
                    }
                    .buttonStyle(HeroButtonStyle())
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func wifiDisconnectedHero(_ current: WiFiCurrent) -> some View {
        HeroCard(gradient: Theme.wifiGradient, padding: 24) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.08)).frame(width: 92, height: 92)
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Wi-Fi 未连接").font(.rounded(23, .bold)).foregroundStyle(.white)
                    Text("无线网卡 \(current.interfaceName) 已开启，但当前没有关联到任何网络。点击右上角“扫描附近网络”查看周围信号。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        model.scanNearby()
                    } label: {
                        Label("扫描附近网络", systemImage: "wifi")
                    }
                    .buttonStyle(HeroButtonStyle())
                    .disabled(model.isScanningNearby)
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Nearby networks

    private var availableBands: [String] {
        let order = ["2.4 GHz", "5 GHz", "6 GHz"]
        let present = Set(model.nearby.map(\.bandGroup))
        return order.filter { present.contains($0) } + present.subtracting(order).sorted()
    }

    private var effectiveBandFilter: String {
        bandFilter == "全部" || availableBands.contains(bandFilter) ? bandFilter : "全部"
    }

    private var filteredNearby: [WiFiNetwork] {
        let filter = effectiveBandFilter
        guard filter != "全部" else { return model.nearby }
        return model.nearby.filter { $0.bandGroup == filter }
    }

    private var nearbySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text("附近网络").font(.rounded(18, .bold))
                        if !model.nearby.isEmpty {
                            Text("\(filteredNearby.count)")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.blue)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.blue.opacity(0.12)))
                        }
                    }
                    Text(nearbySubtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !availableBands.isEmpty && availableBands.count > 1 {
                    HStack(spacing: 2) {
                        ForEach(["全部"] + availableBands, id: \.self) { band in
                            let active = effectiveBandFilter == band
                            Button {
                                bandFilter = band
                            } label: {
                                Text(band)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(active ? Color.white : Color.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background {
                                        if active { Capsule().fill(Theme.blue) }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(Color.primary.opacity(0.05)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
                }
            }

            if let error = model.scanError {
                ErrorBanner(message: error, tint: Theme.rose)
            }
            if let notice = model.scanNotice {
                ErrorBanner(message: notice, tint: Theme.amber)
            }

            if model.isScanningNearby && model.nearby.isEmpty {
                GlassCard {
                    VStack(spacing: 13) {
                        RadarSweepView(tint: Theme.blue, period: 2.0).frame(width: 110, height: 110)
                        Text("正在扫描附近的 Wi-Fi 网络…").font(.system(size: 14, weight: .semibold))
                        Text("CoreWLAN 正在逐个信道监听信标帧，通常需要 2–5 秒。")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else if model.nearby.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "wifi",
                        title: model.hasScannedNearby ? "未发现附近网络" : "尚未扫描附近网络",
                        message: model.locationStatus == .notDetermined || model.isLocationDenied
                            ? "macOS 只有在允许“位置”权限后才会返回附近网络的名称与 BSSID。请先授权，然后点击“扫描附近网络”。"
                            : "点击“扫描附近网络”，列出周围 Wi-Fi 的 SSID、信号强度、信道与安全类型。",
                        actionTitle: model.isScanningNearby ? nil : "扫描附近网络",
                        action: model.isScanningNearby ? nil : { model.scanNearby() }
                    )
                }
            } else if filteredNearby.isEmpty {
                GlassCard {
                    EmptyStateView(symbol: "wifi", title: "该频段没有网络", message: "切换到“全部”或其它频段查看。")
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredNearby) { network in
                        WiFiNetworkCard(network: network)
                    }
                }
            }
        }
    }

    private var nearbySubtitle: String {
        if model.isScanningNearby { return "正在扫描周围无线网络…" }
        guard let scannedAt = model.nearbyScannedAt else {
            return "按信号强度排序 · 点击右上角开始扫描"
        }
        return "按信号强度排序 · 扫描于 \(TimestampFormatter.time(scannedAt)) · 共 \(model.nearby.count) 个 BSSID"
    }
}

// MARK: - Current Wi-Fi hero

private struct WifiCurrentHero: View {
    let current: WiFiCurrent
    let history: [RSSISample]
    let isLocationAuthorized: Bool
    let requestPermission: () -> Void

    var body: some View {
        HeroCard(gradient: Theme.wifiGradient, padding: 24) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 22) {
                    SignalGaugeView(rssi: current.rssi, size: 138)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            StatusDot(color: Theme.accentBright, pulsing: true)
                            Text("当前 Wi-Fi").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.82))
                            Text("· \(current.interfaceName)").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.white.opacity(0.5))
                        }
                        if let ssid = current.ssid, !ssid.isEmpty {
                            Text(ssid)
                                .font(.rounded(28, .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        } else {
                            HStack(spacing: 9) {
                                Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.white.opacity(0.6))
                                Text("网络名称受位置权限保护")
                                    .font(.rounded(21, .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            Button(action: requestPermission) {
                                Label(isLocationAuthorized ? "系统未返回网络名称" : "允许位置访问以显示名称", systemImage: "location.fill")
                            }
                            .buttonStyle(HeroButtonStyle(filled: false))
                            .disabled(isLocationAuthorized)
                        }
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                SignalBarsView(rssi: current.rssi, tint: Theme.accentBright)
                                Text(SignalQuality.label(forRSSI: current.rssi))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.92))
                            }
                            TagView(text: current.security, color: current.security == "开放" ? Theme.amber : Theme.accentBright, icon: current.security == "开放" ? "lock.open.fill" : "lock.fill")
                            if let phy = current.phyMode {
                                TagView(text: phy, color: Theme.blue, icon: "wave.3.right")
                            }
                        }
                        if let bssid = current.bssid {
                            Text("BSSID \(bssid.uppercased())" + (current.countryCode.map { " · 地区代码 \($0)" } ?? ""))
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                    }
                    Spacer(minLength: 0)
                }

                metricsRow

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.path.ecg").font(.system(size: 10.5, weight: .semibold))
                            Text("实时信号强度趋势").font(.system(size: 11.5, weight: .semibold))
                        }
                        Spacer()
                        if let minRSSI = history.map(\.rssi).min(), let maxRSSI = history.map(\.rssi).max() {
                            Text("采样 \(history.count) · 最低 \(minRSSI) / 最高 \(maxRSSI) dBm")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        } else {
                            Text("每秒采样一次")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                    }
                    .foregroundStyle(Color.white.opacity(0.58))
                    RSSISparkline(samples: history, tint: Theme.accentBright)
                        .frame(height: 76)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white.opacity(0.065)))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            }
        }
    }

    private var metricsRow: some View {
        HStack(spacing: 0) {
            metric(label: "噪声", value: current.noise < 0 ? "\(current.noise) dBm" : "—", symbol: "speaker.slash.fill")
            metricDivider
            metric(label: "信噪比 SNR", value: snrText, symbol: "wave.3.right")
            metricDivider
            metric(label: "信道", value: current.channelNumber.map { "\($0)" } ?? "—", symbol: "dot.radiowaves.left.and.right")
            metricDivider
            metric(label: "频段 / 带宽", value: [current.band, current.channelWidth].compactMap { $0 }.joined(separator: " · ").ifEmpty("—"), symbol: "antenna.radiowaves.left.and.right")
            metricDivider
            metric(label: "协商速率", value: current.transmitRate > 0 ? "\(Int(current.transmitRate.rounded())) Mbps" : "—", symbol: "speedometer")
        }
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private var snrText: String {
        guard current.noise < 0 else { return "—" }
        return "\(current.rssi - current.noise) dB"
    }

    private func metric(label: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                Text(label).font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(Color.white.opacity(0.50))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metricDivider: some View {
        Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 30)
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

// MARK: - Nearby network card

private struct WiFiNetworkCard: View {
    let network: WiFiNetwork
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: network.rssi) }
    private var score: Double { min(max(SignalQuality.score(forRSSI: network.rssi), 0.03), 1) }

    var body: some View {
        GlassCard(padding: 14, radius: 17) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        Circle().fill(color.opacity(0.14)).frame(width: 36, height: 36)
                        Image(systemName: network.isOpen ? "wifi" : "lock.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(color)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(network.ssid)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            if network.isConnected {
                                TagView(text: "已连接", color: Theme.accent, icon: "checkmark")
                            }
                        }
                        Text(network.channelLabel + (network.channelWidth.map { " · \($0)" } ?? ""))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(spacing: 5) {
                            SignalBarsView(rssi: network.rssi)
                            Text("\(network.rssi)")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(color)
                            Text("dBm")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(SignalQuality.label(forRSSI: network.rssi))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(color)
                    }
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(5, proxy.size.width * score))
                    }
                }
                .frame(height: 4)

                HStack(spacing: 5) {
                    TagView(text: network.security, color: network.isOpen ? Theme.amber : Color.secondaryLabel, icon: network.isOpen ? "lock.open.fill" : "lock.fill")
                    if let phy = network.phyMode {
                        TagView(text: phy, color: Theme.blue)
                    }
                    Spacer(minLength: 4)
                    if let bssid = network.bssid {
                        Text(bssid.uppercased())
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary.opacity(0.8))
                            .lineLimit(1)
                    }
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(color.opacity(hovering ? 0.35 : 0), lineWidth: 1)
        }
        .onHover { hovering = $0 }
        .hoverScale(hovering, amount: 1.008)
    }
}

extension Color {
    static let secondaryLabel = Color(nsColor: .secondaryLabelColor)
}
