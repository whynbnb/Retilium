import SwiftUI
import AppKit

struct WiFiView: View {
    @Environment(WiFiViewModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var bandFilter = ""
    @State private var selectedNetworkID: String?
    @State private var isInspectorPresented = false
    @AppStorage("settings.viewMode.wifi") private var viewModeRaw = CollectionViewMode.card.rawValue

    private var viewModeBinding: Binding<CollectionViewMode> {
        Binding(
            get: { CollectionViewMode(rawValue: viewModeRaw) ?? .card },
            set: { viewModeRaw = $0.rawValue }
        )
    }

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }

    private var selectedNearby: WiFiNetwork? {
        guard let selectedNetworkID else { return nil }
        return model.nearby.first { $0.id == selectedNetworkID }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Fixed operation panel.
            PageHeader(title: L("Wi-Fi 信号", "Wi-Fi Signals"), subtitle: L("实时监测当前无线连接信号，并扫描附近网络的信道、频段与安全类型。", "Monitor the current connection in real time and scan nearby networks for channel, band and security details."), symbol: AppSection.wifi.symbol) {
                HStack(spacing: 9) {
                    ViewModeToggle(mode: viewModeBinding, tint: Theme.blue)
                    Button {
                        Task { await model.refreshCurrent() }
                    } label: {
                        Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button {
                        model.scanNearby()
                    } label: {
                        if model.isScanningNearby {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(L("正在扫描…", "Scanning…"))
                            }
                        } else {
                            Label(L("扫描附近网络", "Scan Nearby"), systemImage: "wifi")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.blue))
                    .disabled(model.isScanningNearby || model.current?.isPowerOn == false)
                    .help(L("调用 CoreWLAN 扫描周围的 Wi-Fi 网络（通常需要 2–5 秒）", "Scan nearby Wi-Fi networks with CoreWLAN (usually takes 2–5 seconds)"))
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                    permissionBanner
                    heroSection
                    channelAnalysisSection
                    roamingSection
                    Section {
                        nearbyContent
                    } header: {
                        // Sticks to the top of the scroll area so the band filter stays reachable.
                        nearbyHeader
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .windowBackgroundColor))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 34)
                .frame(maxWidth: 1320, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
        }
        .inspectorSidebar(isPresented: isInspectorPresented, onDismiss: closeInspector) {
            WiFiInspectorView(network: selectedNearby)
        }
        .detailsSidebarToolbar(isPresented: isInspectorPresented) {
            toggleInspector()
        }
        .task {
            model.requestLocationPermission()
            if ProcessInfo.processInfo.environment["RETILIUM_SCAN_NEARBY"] == "1", !model.hasScannedNearby, !model.isScanningNearby {
                model.scanNearby()
            }
            if ProcessInfo.processInfo.environment["RETILIUM_OPEN_FIRST_WIFI"] == "1" {
                Task { @MainActor in
                    for _ in 0..<48 {
                        if selectedNetworkID == nil, let first = model.nearby.first {
                            selectedNetworkID = first.id
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                }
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
        .onChange(of: selectedNetworkID) { _, newValue in
            updateInspector(presented: newValue != nil)
        }
        .onChange(of: model.nearby) { _, nearby in
            if let id = selectedNetworkID, !nearby.contains(where: { $0.id == id }) {
                selectedNetworkID = nil
            }
        }
    }

    // MARK: Channel analysis & roaming

    @ViewBuilder
    private var channelAnalysisSection: some View {
        if !model.nearby.isEmpty {
            let analysis = WiFiChannelAnalyzer.analyze(networks: model.nearby, current: model.current)
            if !analysis.usages.isEmpty {
                GlassCard(padding: 16, radius: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 9) {
                            IconBubble(symbol: "chart.bar.xaxis", tint: Theme.blue, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L("信道分析", "Channel Analysis"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text(L("基于附近 \(model.nearby.count) 个网络的扫描结果，估算信道占用并推荐最佳信道。", "Based on \(model.nearby.count) nearby networks; estimates channel occupancy and recommends the best channel."))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                        }

                        if !analysis.recommendations.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 420), spacing: 10)], alignment: .leading, spacing: 10) {
                                ForEach(analysis.recommendations) { recommendation in
                                    recommendationCard(recommendation)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(analysis.bandGroups) { group in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(group.band)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 56, alignment: .leading)
                                        .padding(.top, 4)
                                    FlowLayout(spacing: 6) {
                                        ForEach(group.usages) { usage in
                                            channelUsageChip(usage, currentChannel: currentChannel(for: usage.band))
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            channelLegend(L("1 个网络", "1 network"), color: Theme.blue)
                            channelLegend(L("2 个网络", "2 networks"), color: Theme.amber)
                            channelLegend(L("3 个及以上", "3 or more"), color: Theme.rose)
                            channelLegend(L("当前信道（高亮描边）", "Current channel (outlined)"), color: Theme.accent)
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func currentChannel(for band: String) -> Int? {
        guard let current = model.current, current.band == band else { return nil }
        return current.channelNumber
    }

    private func recommendationCard(_ recommendation: WiFiChannelRecommendation) -> some View {
        HStack(alignment: .top, spacing: 9) {
            IconBubble(symbol: "dot.radiowaves.left.and.right", tint: Theme.green, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("\(recommendation.band) · \(L("信道", "Channel")) \(recommendation.channel)")
                        .font(.system(size: 12.5, weight: .semibold))
                    if recommendation.isCurrent {
                        TagView(text: L("当前", "Current"), color: Theme.accent)
                    }
                }
                Text(recommendation.interferingNetworks == 0
                     ? L("无重叠网络 · 空闲", "No overlapping networks · clear")
                     : L("\(recommendation.interferingNetworks) 个重叠网络 · 干扰评分 \(String(format: "%.1f", recommendation.score))", "\(recommendation.interferingNetworks) overlapping · score \(String(format: "%.1f", recommendation.score))"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.green.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.green.opacity(0.16), lineWidth: 0.8))
    }

    private func channelUsageChip(_ usage: WiFiChannelUsage, currentChannel: Int?) -> some View {
        let tint: Color = usage.networkCount >= 3 ? Theme.rose : (usage.networkCount == 2 ? Theme.amber : Theme.blue)
        let isCurrent = currentChannel == usage.channel
        return HStack(spacing: 4) {
            Text(L("信道 \(usage.channel)", "Ch \(usage.channel)"))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
            Text("×\(usage.networkCount)")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            if let rssi = usage.strongestRSSI {
                Text("\(rssi) dBm")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .opacity(0.8)
            }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(isCurrent ? 0.16 : 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(isCurrent ? Theme.accent : tint.opacity(0.22), lineWidth: isCurrent ? 1.4 : 0.8))
        .help(L("信道 \(usage.channel) · \(usage.networkCount) 个网络 · 最强信号 \(usage.strongestRSSI.map { "\($0) dBm" } ?? "—")", "Channel \(usage.channel) · \(usage.networkCount) networks · strongest \(usage.strongestRSSI.map { "\($0) dBm" } ?? "—")"))
    }

    private func channelLegend(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
        }
        .fixedSize()
    }

    @ViewBuilder
    private var roamingSection: some View {
        if !model.roamingEvents.isEmpty {
            GlassCard(padding: 16, radius: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        IconBubble(symbol: "arrow.triangle.swap", tint: Theme.accent, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("漫游 / 切换记录", "Roaming History"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(L("检测到接入点 BSSID 变化时自动记录，用于排查漫游与信号切换。", "Recorded automatically whenever the access point BSSID changes, to help diagnose roaming and handoffs."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(L("清空", "Clear")) {
                            model.clearRoamingEvents()
                        }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                    ForEach(Array(model.roamingEvents.prefix(8).enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider().opacity(0.5) }
                        HStack(spacing: 10) {
                            Text(TimestampFormatter.dateTime(event.date))
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 128, alignment: .leading)
                                .lineLimit(1)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(event.fromSSID ?? L("未知网络", "Unknown"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    Text(event.toSSID ?? L("未知网络", "Unknown"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                }
                                Text(event.bssidSummary)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if let fromRSSI = event.fromRSSI, let toRSSI = event.toRSSI {
                                HStack(spacing: 4) {
                                    Text("\(fromRSSI)")
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    Text("\(toRSSI) dBm")
                                        .foregroundStyle(Theme.signalColor(forRSSI: toRSSI))
                                }
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            }
                        }
                    }
                    if model.roamingEvents.count > 8 {
                        Text(L("仅显示最近 8 条，共记录 \(model.roamingEvents.count) 条", "Showing the latest 8 of \(model.roamingEvents.count) events"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Inspector sidebar

    private func updateInspector(presented: Bool) {
        guard presented != isInspectorPresented else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            isInspectorPresented = presented
        }
    }

    private func toggleInspector() {
        if isInspectorPresented {
            closeInspector()
        } else {
            updateInspector(presented: true)
        }
    }

    private func closeInspector() {
        updateInspector(presented: false)
        selectedNetworkID = nil
    }

    // MARK: Permission banner

    @ViewBuilder
    private var permissionBanner: some View {
        if model.current == nil {
            EmptyView()
        } else if model.locationStatus == .notDetermined {
            bannerCard(
                symbol: "location.fill", tint: Theme.amber,
                title: L("需要位置权限来读取 Wi-Fi 名称", "Location Access Is Required to Read Wi-Fi Names"),
                message: L("macOS 要求应用获得“位置”授权后，才允许读取当前网络名称（SSID / BSSID）并扫描附近网络。信号强度、信道与速率不受影响。", "macOS requires Location authorization before an app can read the current network name (SSID / BSSID) or scan nearby networks. Signal strength, channel and link rate are unaffected."),
                buttonTitle: L("允许访问位置", "Allow Location Access")
            ) {
                model.requestLocationPermission()
            }
        } else if model.isLocationDenied {
            bannerCard(
                symbol: "location.slash.fill", tint: Theme.rose,
                title: L("位置权限已关闭，Wi-Fi 名称与附近网络被系统隐藏", "Location Access Is Off; Wi-Fi Names and Nearby Networks Are Hidden"),
                message: L("Retilium 仍可显示当前连接的 RSSI、噪声、信道与协商速率。如需查看网络名称，请在“系统设置 › 隐私与安全性 › 定位服务”中允许 Retilium。", "Retilium can still show RSSI, noise, channel and link rate. To see network names, allow Retilium in System Settings › Privacy & Security › Location Services."),
                buttonTitle: L("打开系统设置", "Open System Settings")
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
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.20), lineWidth: 1))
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
                    ProgressView().controlSize(.small).tint(hero.accent)
                    Text(L("正在读取 Wi-Fi 状态…", "Reading Wi-Fi status…"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(hero.secondaryText)
                    Spacer()
                }
                .frame(height: 90)
            }
        }
    }

    private func wifiOffHero(_ current: WiFiCurrent) -> some View {
        HeroCard(padding: 22) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(hero.insetFill).frame(width: 92, height: 92)
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(hero.secondaryText)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Wi-Fi 已关闭", "Wi-Fi Is Off")).font(.display(23, .bold)).foregroundStyle(hero.primaryText)
                    Text(L("无线网卡 \(current.interfaceName) 当前处于关闭状态。打开 Wi-Fi 后即可查看实时信号、信道与附近网络。", "Wireless interface \(current.interfaceName) is currently off. Turn on Wi-Fi to view live signal, channel and nearby networks."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(hero.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        openWiFiSettings()
                    } label: {
                        Label(L("打开 Wi-Fi 设置", "Open Wi-Fi Settings"), systemImage: "gearshape")
                    }
                    .buttonStyle(HeroButtonStyle())
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func wifiDisconnectedHero(_ current: WiFiCurrent) -> some View {
        HeroCard(padding: 22) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(hero.insetFill).frame(width: 92, height: 92)
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(hero.secondaryText)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Wi-Fi 未连接", "Wi-Fi Not Connected")).font(.display(23, .bold)).foregroundStyle(hero.primaryText)
                    Text(L("无线网卡 \(current.interfaceName) 已开启，但当前没有关联到任何网络。点击右上角“扫描附近网络”查看周围信号。", "Wireless interface \(current.interfaceName) is on but not associated with any network. Click “Scan Nearby” to view surrounding signals."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(hero.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        model.scanNearby()
                    } label: {
                        Label(L("扫描附近网络", "Scan Nearby"), systemImage: "wifi")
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

    private var allBandsLabel: String { L("全部", "All") }

    private var effectiveBandFilter: String {
        if bandFilter.isEmpty || bandFilter == allBandsLabel { return allBandsLabel }
        return availableBands.contains(bandFilter) ? bandFilter : allBandsLabel
    }

    private var filteredNearby: [WiFiNetwork] {
        let filter = effectiveBandFilter
        guard filter != allBandsLabel else { return model.nearby }
        return model.nearby.filter { $0.bandGroup == filter }
    }

    private var nearbyHeader: some View {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(L("附近网络", "Nearby Networks")).font(.display(18, .bold))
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
                        ForEach([allBandsLabel] + availableBands, id: \.self) { band in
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
    }

    private var nearbyContent: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                        Text(L("正在扫描附近的 Wi-Fi 网络…", "Scanning nearby Wi-Fi networks…")).font(.system(size: 14, weight: .semibold))
                        Text(L("CoreWLAN 正在逐个信道监听信标帧，通常需要 2–5 秒。", "CoreWLAN is listening for beacon frames on each channel. This usually takes 2–5 seconds."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else if model.nearby.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "wifi",
                        title: model.hasScannedNearby ? L("未发现附近网络", "No Nearby Networks Found") : L("尚未扫描附近网络", "Nearby Networks Not Scanned Yet"),
                        message: !model.isLocationAuthorized
                            ? L("macOS 只有在允许“位置”权限后才会返回附近网络的名称与 BSSID。授权后会自动开始扫描。", "macOS only returns nearby network names and BSSIDs after Location access is granted. Scanning starts automatically once you authorize.")
                            : L("点击“扫描附近网络”，列出周围 Wi-Fi 的 SSID、信号强度、信道与安全类型。", "Click “Scan Nearby” to list surrounding Wi-Fi SSIDs, signal strength, channels and security."),
                        actionTitle: model.isScanningNearby ? nil : L("扫描附近网络", "Scan Nearby"),
                        action: model.isScanningNearby ? nil : { model.scanNearby() }
                    )
                }
            } else if filteredNearby.isEmpty {
                GlassCard {
                    EmptyStateView(symbol: "wifi", title: L("该频段没有网络", "No Networks in This Band"), message: L("切换到“全部”或其它频段查看。", "Switch to “All” or another band to see more networks."))
                }
            } else if viewModeBinding.wrappedValue == .list {
                LazyVStack(spacing: 8) {
                    ForEach(filteredNearby) { network in
                        WiFiNetworkListRow(network: network, isSelected: selectedNetworkID == network.id) {
                            selectedNetworkID = network.id
                        }
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredNearby) { network in
                        WiFiNetworkCard(network: network, isSelected: selectedNetworkID == network.id) {
                            selectedNetworkID = network.id
                        }
                    }
                }
            }
        }
    }

    private var nearbySubtitle: String {
        if model.isScanningNearby { return L("正在扫描周围无线网络…", "Scanning surrounding wireless networks…") }
        guard let scannedAt = model.nearbyScannedAt else {
            return L("按信号强度排序 · 点击右上角开始扫描", "Sorted by signal strength · click Scan Nearby to start")
        }
        return L("按信号强度排序 · 扫描于 \(TimestampFormatter.time(scannedAt)) · 共 \(model.nearby.count) 个 BSSID", "Sorted by signal strength · scanned at \(TimestampFormatter.time(scannedAt)) · \(model.nearby.count) BSSIDs")
    }
}

// MARK: - Current Wi-Fi hero

private struct WifiCurrentHero: View {
    let current: WiFiCurrent
    let history: [RSSISample]
    let isLocationAuthorized: Bool
    let requestPermission: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }

    var body: some View {
        HeroCard(padding: 22) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 22) {
                    SignalGaugeView(rssi: current.rssi, size: 138, onDark: hero.isDark)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            StatusDot(color: hero.accent, pulsing: true)
                            Text(L("当前 Wi-Fi", "Current Wi-Fi")).font(.system(size: 12, weight: .semibold)).foregroundStyle(hero.primaryText.opacity(0.86))
                            Text("· \(current.interfaceName)").font(.system(size: 12, weight: .medium)).foregroundStyle(hero.tertiaryText)
                        }
                        if let ssid = current.ssid, !ssid.isEmpty {
                            Text(ssid)
                                .font(.display(28, .bold))
                                .foregroundStyle(hero.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        } else {
                            HStack(spacing: 9) {
                                Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(hero.secondaryText)
                                Text(L("网络名称受位置权限保护", "Network Name Protected by Location Access"))
                                    .font(.display(21, .bold))
                                    .foregroundStyle(hero.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            Button(action: requestPermission) {
                                Label(isLocationAuthorized ? L("系统未返回网络名称", "System Did Not Return a Network Name") : L("允许位置访问以显示名称", "Allow Location Access to Show Name"), systemImage: "location.fill")
                            }
                            .buttonStyle(HeroButtonStyle(filled: false))
                            .disabled(isLocationAuthorized)
                        }
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                SignalBarsView(rssi: current.rssi, tint: hero.accent)
                                Text(SignalQuality.label(forRSSI: current.rssi))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(hero.primaryText)
                            }
                            TagView(text: current.security, color: current.security == L("开放", "Open") ? Theme.amber : hero.accent, icon: current.security == L("开放", "Open") ? "lock.open.fill" : "lock.fill")
                            if let phy = current.phyMode {
                                TagView(text: phy, color: Theme.blue, icon: "wave.3.right")
                            }
                        }
                        if let bssid = current.bssid {
                            Text("BSSID \(bssid.uppercased())" + (current.countryCode.map { L(" · 地区代码 \($0)", " · Country \($0)") } ?? ""))
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(hero.faintText)
                        }
                        if let hardwareDetail {
                            Text(hardwareDetail)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(hero.faintText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 0)
                }

                metricsRow

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.path.ecg").font(.system(size: 10.5, weight: .semibold))
                            Text(L("实时信号强度趋势", "Live RSSI Trend")).font(.system(size: 11.5, weight: .semibold))
                        }
                        Spacer()
                        if let minRSSI = history.map(\.rssi).min(), let maxRSSI = history.map(\.rssi).max() {
                            Text(L("采样 \(history.count) · 最低 \(minRSSI) / 最高 \(maxRSSI) dBm", "\(history.count) samples · min \(minRSSI) / max \(maxRSSI) dBm"))
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        } else {
                            Text(L("每秒采样一次", "One sample per second"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                    }
                    .foregroundStyle(hero.tertiaryText)
                    RSSISparkline(samples: history, tint: hero.accent, onDark: hero.isDark)
                        .frame(height: 76)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hero.softFill))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hero.insetStroke, lineWidth: 1))
            }
        }
    }

    private var hardwareDetail: String? {
        var parts: [String] = []
        if let mac = current.hardwareAddress {
            parts.append(L("网卡 MAC \(mac)", "Adapter MAC \(mac)"))
        }
        if current.transmitPowerMW > 0 {
            if let dbm = current.transmitPowerDBm {
                parts.append(L("发射功率 \(current.transmitPowerMW) mW（\(String(format: "%.1f", dbm)) dBm）", "TX Power \(current.transmitPowerMW) mW (\(String(format: "%.1f", dbm)) dBm)"))
            } else {
                parts.append(L("发射功率 \(current.transmitPowerMW) mW", "TX Power \(current.transmitPowerMW) mW"))
            }
        }
        if current.interfaceMode != "—" {
            parts.append(L("模式 \(current.interfaceMode)", "Mode \(current.interfaceMode)"))
        }
        if current.supportedChannelCount > 0 {
            parts.append(L("支持 \(current.supportedChannelCount) 个信道", "\(current.supportedChannelCount) supported channels"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var channelAndFrequency: String {
        guard let channel = current.channelNumber else { return "—" }
        if let frequency = current.frequencyMHz {
            return "\(channel) · \(frequency) MHz"
        }
        return "\(channel)"
    }

    private var metricsRow: some View {
        HStack(spacing: 0) {
            metric(label: L("噪声", "Noise"), value: current.noise < 0 ? "\(current.noise) dBm" : "—", symbol: "speaker.slash.fill")
            metricDivider
            metric(label: L("信噪比 SNR", "SNR"), value: snrText, symbol: "wave.3.right")
            metricDivider
            metric(label: L("信道 / 频率", "Channel / Freq"), value: channelAndFrequency, symbol: "dot.radiowaves.left.and.right")
            metricDivider
            metric(label: L("频段 / 带宽", "Band / Width"), value: [current.band, current.channelWidth].compactMap { $0 }.joined(separator: " · ").ifEmpty("—"), symbol: "antenna.radiowaves.left.and.right")
            metricDivider
            metric(label: L("协商速率", "Link Rate"), value: current.transmitRate > 0 ? "\(Int(current.transmitRate.rounded())) Mbps" : "—", symbol: "speedometer")
        }
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hero.softFill))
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
            .foregroundStyle(hero.tertiaryText)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(hero.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metricDivider: some View {
        Rectangle().fill(hero.divider).frame(width: 1, height: 30)
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

// MARK: - Nearby network card

private struct WiFiNetworkCard: View {
    let network: WiFiNetwork
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: network.rssi) }
    private var score: Double { min(max(SignalQuality.score(forRSSI: network.rssi), 0.03), 1) }

    var body: some View {
        GlassCard(padding: 14, radius: 12) {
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
                                TagView(text: L("已连接", "Connected"), color: Theme.accent, icon: "checkmark")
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
                            .fill(color)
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
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Theme.blue.opacity(0.85) : color.opacity(hovering ? 0.35 : 0),
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering = $0 }
        .onTapGesture(perform: onSelect)
        .hoverScale(hovering, amount: 1.008)
    }
}

// MARK: - Nearby network list row

private struct WiFiNetworkListRow: View {
    let network: WiFiNetwork
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: network.rssi) }

    var body: some View {
        Button(action: onSelect) {
            GlassCard(padding: 12, radius: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(color.opacity(0.14)).frame(width: 36, height: 36)
                        Image(systemName: network.isOpen ? "wifi" : "lock.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(color)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(network.ssid.isEmpty ? L("隐藏的网络", "Hidden Network") : network.ssid)
                                .font(.system(size: 13.5, weight: .semibold))
                                .lineLimit(1)
                            if network.isConnected {
                                TagView(text: L("已连接", "Connected"), color: Theme.accent, icon: "checkmark")
                            }
                        }
                        HStack(spacing: 5) {
                            Text(network.channelLabel + (network.channelWidth.map { " · \($0)" } ?? ""))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            TagView(text: network.security, color: network.isOpen ? Theme.amber : Color.secondaryLabel, icon: network.isOpen ? "lock.open.fill" : "lock.fill")
                            if let phy = network.phyMode {
                                TagView(text: phy, color: Theme.blue)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let bssid = network.bssid {
                        Text(bssid.uppercased())
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary.opacity(0.8))
                            .lineLimit(1)
                            .frame(width: 124, alignment: .trailing)
                    }

                    VStack(alignment: .trailing, spacing: 2) {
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
                    .frame(width: 126, alignment: .trailing)
                }
                .frame(minHeight: 36)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Theme.blue.opacity(0.85) : color.opacity(hovering ? 0.35 : 0),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension Color {
    static let secondaryLabel = Color(nsColor: .secondaryLabelColor)
}
