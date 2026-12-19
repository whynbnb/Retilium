import SwiftUI

struct DashboardView: View {
    @Binding var selection: AppSection?
    var onPreviewReport: () -> Void

    @Environment(SystemInfoViewModel.self) private var system
    @Environment(LANScannerViewModel.self) private var lan
    @Environment(LocalPortsViewModel.self) private var ports
    @Environment(WiFiViewModel.self) private var wifi
    @Environment(BluetoothScanner.self) private var bluetooth
    @Environment(NetworkThroughputMonitor.self) private var throughput

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: L("网络概览", "Overview"),
                subtitle: L("本机网络状态、局域网设备、端口占用与无线信号概览。", "An overview of local network status, LAN devices, port ownership and wireless signals."),
                symbol: AppSection.dashboard.symbol
            ) {
                Button {
                    onPreviewReport()
                } label: {
                    Label(L("快速查看报告", "Quick Look Report"), systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(SecondaryButtonStyle())
                .help(L("使用 Quick Look 预览完整网络诊断报告（⇧⌘P）", "Preview the full network diagnostics report with Quick Look (⇧⌘P)"))
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    DashboardHeroCard(selection: $selection)
                    statGrid
                    DashboardSystemStrip { selection = .system }
                }
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 34)
                .frame(maxWidth: 1320, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
        }
        .pinnedToAvailableSize()
        .task {
            await system.loadIfNeeded()
            while !Task.isCancelled {
                await wifi.refreshCurrent()
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
        }
        .task {
            // First reading establishes the baseline; subsequent readings once per second
            // produce live download/upload rates.
            await throughput.sample()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
                await throughput.sample()
            }
        }
    }

    private var statGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
            spacing: 16
        ) {
            DashboardWiFiCard { selection = .wifi }
            DashboardLANCard { selection = .lan }
            DashboardPortsCard { selection = .ports }
            DashboardBluetoothCard { selection = .bluetooth }
        }
    }
}

// MARK: - Hero

private struct DashboardHeroCard: View {
    @Binding var selection: AppSection?
    @Environment(SystemInfoViewModel.self) private var system
    @Environment(WiFiViewModel.self) private var wifi
    @Environment(NetworkThroughputMonitor.self) private var throughput
    @Environment(\.colorScheme) private var colorScheme

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }
    private var uploadTint: Color {
        colorScheme == .dark
            ? Color(red: 0.50, green: 0.68, blue: 0.98)
            : Color(red: 0.20, green: 0.42, blue: 0.74)
    }

    private var network: NetworkSnapshot? { system.network }
    private var primary: NetworkInterfaceInfo? { network?.primaryInterface }
    private var isOnline: Bool { !(network?.activeInterfaces.isEmpty ?? true) }

    var body: some View {
        HeroCard(padding: 22) {
            VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 8) {
                        HStack(spacing: 7) {
                            StatusDot(color: isOnline ? Theme.green : hero.faintText, pulsing: isOnline)
                            Text(statusTitle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(hero.primaryText)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(hero.insetFill))
                        .overlay(Capsule().strokeBorder(hero.insetStroke, lineWidth: 0.8))

                        if let primary {
                            Text("\(primary.kindLabel) · \(primary.name)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(hero.secondaryText)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 7) {
                            throughputPill(
                                symbol: "arrow.down",
                                label: L("下行", "Down"),
                                value: ByteFormatter.rate(throughput.downloadBytesPerSecond),
                                tint: hero.accent
                            )
                            throughputPill(
                                symbol: "arrow.up",
                                label: L("上行", "Up"),
                                value: ByteFormatter.rate(throughput.uploadBytesPerSecond),
                                tint: uploadTint
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("本机 IP 地址", "Local IP Address"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(hero.tertiaryText)
                        HStack(alignment: .center, spacing: 10) {
                            Text(primary?.primaryIPv4?.addressString ?? "—")
                                .font(.display(36, .bold))
                                .monospacedDigit()
                                .foregroundStyle(hero.primaryText)
                            if let ip = primary?.primaryIPv4?.addressString {
                                Button {
                                    copyToPasteboard(ip)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(hero.primaryText.opacity(0.8))
                                        .frame(width: 28, height: 28)
                                        .background(Circle().fill(hero.insetFill))
                                }
                                .buttonStyle(.plain)
                                .help(L("复制本机 IP 地址", "Copy local IP address"))
                            }
                        }
                    }

                    if let snapshot = system.snapshot {
                        Text("\(snapshot.software.computerName) · \(snapshot.hardware.chip) · \(snapshot.hardware.modelName)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(hero.secondaryText)
                            .lineLimit(1)
                    } else {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small).tint(hero.accent)
                            Text(L("正在读取硬件与网络信息…", "Reading hardware and network information…"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(hero.secondaryText)
                        }
                    }

                    Spacer(minLength: 2)

                    HStack(spacing: 0) {
                        heroMetric(symbol: "arrow.triangle.branch", label: L("默认网关", "Gateway"), value: network?.defaultGateway ?? "—")
                        heroDivider
                        heroMetric(symbol: "globe", label: L("DNS 服务器", "DNS Server"), value: network?.dnsServers.first ?? "—")
                        heroDivider
                        heroMetric(symbol: "network", label: L("子网", "Subnet"), value: primary?.primaryIPv4.map { "\($0.networkString)/\($0.prefixLength)" } ?? "—")
                        heroDivider
                        heroMetric(symbol: "wifi", label: "Wi-Fi", value: wifi.current?.ssid ?? (wifi.current?.isPowerOn == false ? L("已关闭", "Off") : (wifi.isConnected ? L("已连接", "Connected") : "—")))
                    }
                    .padding(.top, 2)

                    if throughput.history.count >= 2 {
                        HStack(spacing: 10) {
                            Text(L("实时流量 · 最近 40 秒", "Live throughput · last 40 s"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(hero.tertiaryText)
                                .fixedSize()
                            ThroughputSparkline(
                                samples: throughput.history,
                                downloadColor: hero.accent,
                                uploadColor: uploadTint,
                                gridColor: hero.divider
                            )
                            .frame(height: 26)
                            .frame(maxWidth: .infinity)
                            legendDot(L("下载", "Download"), color: hero.accent)
                            legendDot(L("上传", "Upload"), color: uploadTint)
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func throughputPill(symbol: String, label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(hero.tertiaryText)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(hero.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(hero.insetFill))
        .overlay(Capsule().strokeBorder(hero.insetStroke, lineWidth: 0.8))
        .fixedSize()
    }

    private func legendDot(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(hero.tertiaryText)
        }
        .fixedSize()
    }

    private var statusTitle: String {
        guard let network else { return L("正在检测网络…", "Detecting network…") }
        return network.activeInterfaces.isEmpty ? L("未连接网络", "Not Connected") : L("网络已连接", "Network Connected")
    }

    private func heroMetric(symbol: String, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
                Text(label).font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(hero.tertiaryText)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(hero.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroDivider: some View {
        Rectangle()
            .fill(hero.divider)
            .frame(width: 1, height: 32)
            .padding(.horizontal, 14)
    }
}

/// Minimal dual-series sparkline used for the live throughput strip in the overview hero.
private struct ThroughputSparkline: View {
    let samples: [ThroughputSample]
    let downloadColor: Color
    let uploadColor: Color
    let gridColor: Color

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let maximum = max(
                samples.map { max($0.downloadBytesPerSecond, $0.uploadBytesPerSecond) }.max() ?? 0,
                1
            )
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height - 0.5))
                    path.addLine(to: CGPoint(x: width, y: height - 0.5))
                }
                .stroke(gridColor, lineWidth: 0.8)
                line(values: samples.map(\.downloadBytesPerSecond), maximum: maximum, width: width, height: height)
                    .stroke(downloadColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                line(values: samples.map(\.uploadBytesPerSecond), maximum: maximum, width: width, height: height)
                    .stroke(uploadColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }

    private func line(values: [Double], maximum: Double, width: CGFloat, height: CGFloat) -> Path {
        var path = Path()
        guard values.count >= 2 else { return path }
        let step = width / CGFloat(values.count - 1)
        let inset: CGFloat = 2
        for (index, value) in values.enumerated() {
            let x = CGFloat(index) * step
            let normalized = min(max(value / maximum, 0), 1)
            let y = (height - inset) - CGFloat(normalized) * (height - inset * 2)
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

// MARK: - Stat cards

private struct DashboardStatCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @ViewBuilder var content: Content

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            GlassCard(padding: 16, radius: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 9) {
                        IconBubble(symbol: symbol, tint: tint, size: 29)
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.secondary.opacity(hovering ? 1 : 0.55))
                    }
                    content
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 138, maxHeight: .infinity, alignment: .topLeading)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(tint.opacity(hovering ? 0.35 : 0), lineWidth: 1.2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .hoverScale(hovering, amount: 1.008)
    }
}

private struct DashboardWiFiCard: View {
    let action: () -> Void
    @Environment(WiFiViewModel.self) private var wifi

    var body: some View {
        DashboardStatCard(title: L("Wi-Fi 信号", "Wi-Fi Signal"), symbol: "wifi", tint: Theme.blue, action: action) {
            if let current = wifi.current {
                if !current.isPowerOn {
                    compactMessage(
                        symbol: "wifi.slash",
                        title: L("Wi-Fi 已关闭", "Wi-Fi Is Off"),
                        detail: L("在系统设置中打开 Wi-Fi 后即可查看实时信号。", "Turn on Wi-Fi in System Settings to view live signal strength.")
                    )
                } else if current.isAssociated {
                    HStack(alignment: .center, spacing: 14) {
                        SignalGaugeView(rssi: current.rssi, size: 66, onDark: false)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(current.ssid ?? L("Wi-Fi 已连接", "Wi-Fi Connected"))
                                .font(.system(size: 15.5, weight: .bold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                SignalBarsView(rssi: current.rssi)
                                Text(SignalQuality.label(forRSSI: current.rssi))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.signalColor(forRSSI: current.rssi))
                            }
                            Text(channelLine(current))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    RSSISparkline(samples: wifi.history, tint: Theme.blue, onDark: false)
                        .frame(height: 34)
                    if !current.hasName {
                        Text(wifi.isLocationAuthorized ? L("系统未提供网络名称", "System did not provide a network name") : L("允许位置权限后显示网络名称（点击进入 Wi-Fi 页面）", "Allow Location access to show the network name (click to open Wi-Fi)"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.amber)
                            .lineLimit(1)
                    }
                } else {
                    compactMessage(
                        symbol: "wifi.exclamationmark",
                        title: L("Wi-Fi 未连接", "Wi-Fi Not Connected"),
                        detail: L("无线网卡已开启，但当前没有关联到任何网络。", "The wireless interface is on but not associated with any network.")
                    )
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("正在读取 Wi-Fi 状态…", "Reading Wi-Fi status…")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
            }
        }
    }

    private func channelLine(_ current: WiFiCurrent) -> String {
        var parts: [String] = []
        if let channel = current.channelNumber { parts.append(L("信道 \(channel)", "Ch \(channel)")) }
        if let band = current.band { parts.append(band) }
        if let width = current.channelWidth { parts.append(width) }
        return parts.isEmpty ? (current.phyMode ?? "—") : parts.joined(separator: " · ")
    }

    private func compactMessage(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary.opacity(0.7))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
    }
}

private struct DashboardLANCard: View {
    let action: () -> Void
    @Environment(LANScannerViewModel.self) private var lan

    var body: some View {
        DashboardStatCard(title: L("局域网设备", "LAN Devices"), symbol: "point.3.connected.trianglepath.dotted", tint: Theme.accent, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = lan.hasAutoScanned || lan.isScanning
                Text(hasData ? "\(lan.devices.count)" : L("未扫描", "Not Scanned"))
                    .font(.display(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text(L("台设备", "devices"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if lan.isScanning {
                    HStack(spacing: 6) {
                        LiveWaveIndicator(tint: Theme.accent)
                        Text(L("扫描中 \(Int(lan.progress * 100))%", "Scanning \(Int(lan.progress * 100))%"))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.accent)
                    }
                } else if lan.hasAutoScanned, let scan = lan.lastScan {
                    Text("\(String(format: "%.1f", scan.duration)) s")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
            }

            if lan.isScanning {
                VStack(alignment: .leading, spacing: 5) {
                    ProgressPill(progress: lan.progress, tint: Theme.accent)
                    Text(lan.progressMessage.isEmpty ? L("正在探测主机与端口…", "Probing hosts and ports…") : lan.progressMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if lan.hasAutoScanned {
                HStack(spacing: 6) {
                    Text(L("开放端口 \(lan.totalOpenPorts) 个", "\(lan.totalOpenPorts) open ports"))
                    Text("·")
                    Text(L("\(lan.devices.filter { $0.macAddress != nil }.count) 台有 MAC 信息", "\(lan.devices.filter { $0.macAddress != nil }.count) with MAC"))
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                devicePreview
            } else {
                Text(L("尚未扫描。进入页面后会立即扫描局域网设备、服务与开放端口。", "Not scanned yet. Opening the page starts a LAN scan for devices, services and open ports."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var devicePreview: some View {
        if lan.devices.isEmpty {
            Text(L("本次扫描未发现设备，可尝试切换网络接口或选择“深度”模式。", "No devices found in this scan. Try another interface or “Deep” mode."))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        } else {
            HStack(spacing: 8) {
                ForEach(lan.devices.prefix(2)) { device in
                    HStack(spacing: 6) {
                        Image(systemName: device.kind.symbolName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(device.displayName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                            Text(device.ip)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.04)))
                }
            }
        }
    }
}

private struct DashboardPortsCard: View {
    let action: () -> Void
    @Environment(LocalPortsViewModel.self) private var ports

    var body: some View {
        DashboardStatCard(title: L("本机端口占用", "Local Ports"), symbol: "list.bullet.rectangle.portrait", tint: Theme.violet, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = ports.hasScanned || ports.isScanning
                Text(hasData ? "\(ports.entries.count)" : L("未读取", "Not Read"))
                    .font(.display(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text(L("个监听 / 绑定", "listeners / binds"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if ports.isScanning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(L("读取中…", "Reading…")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                } else if ports.hasScanned {
                    TagView(text: ports.isPrivileged ? L("含系统进程", "System Processes") : L("当前用户", "Current User"), color: ports.isPrivileged ? Theme.violet : .secondary, icon: ports.isPrivileged ? "lock.open.fill" : "person.fill")
                }
            }
            if ports.hasScanned {
                Text(L("TCP \(ports.tcpCount) · UDP \(ports.udpCount) · \(ports.processCount) 个进程", "TCP \(ports.tcpCount) · UDP \(ports.udpCount) · \(ports.processCount) processes"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                portPreview
            } else {
                Text(L("正在通过 lsof 读取本机正在监听的 TCP 端口与绑定的 UDP 端口。", "Reading local TCP listening ports and bound UDP ports via lsof."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var portPreview: some View {
        if ports.entries.isEmpty {
            Text(L("当前权限下没有发现监听端口。", "No listening ports found with the current permissions."))
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        } else {
            let previews = Array(ports.entries.prefix(2))
            HStack(spacing: 8) {
                ForEach(previews) { entry in
                    HStack(spacing: 7) {
                        Text(verbatim: "\(entry.port)")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(entry.transport == .tcp ? Theme.accent : Theme.amber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill((entry.transport == .tcp ? Theme.accent : Theme.amber).opacity(0.12)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(entry.processName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                            Text(verbatim: "PID \(entry.pid) · \(entry.transport.rawValue)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.04)))
                }
            }
        }
    }
}

private struct DashboardBluetoothCard: View {
    let action: () -> Void
    @Environment(BluetoothScanner.self) private var bluetooth

    var body: some View {
        DashboardStatCard(title: L("低功耗蓝牙", "Bluetooth LE"), symbol: "dot.radiowaves.left.and.right", tint: Theme.violet, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = bluetooth.isScanning || !bluetooth.devices.isEmpty
                Text(hasData ? "\(bluetooth.devices.count)" : L("未扫描", "Not Scanned"))
                    .font(.display(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text(L("台 BLE 设备", "BLE devices"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if bluetooth.isScanning {
                    HStack(spacing: 6) {
                        LiveWaveIndicator(tint: Theme.violet)
                        Text(L("监听中", "Listening")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.violet)
                    }
                } else {
                    let idle = bluetooth.availability == .poweredOn || bluetooth.availability == .idle
                    TagView(text: idle ? L("未扫描", "Not Scanned") : bluetooth.availability.title, color: idle ? Color.secondary : Theme.amber)
                }
            }

            if bluetooth.isScanning {
                if let strongest = bluetooth.devices.first {
                    Text(L("最强信号：\(strongest.displayName) · \(strongest.rssi) dBm", "Strongest: \(strongest.displayName) · \(strongest.rssi) dBm"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    devicePreview
                } else {
                    Text(L("正在监听附近低功耗蓝牙广播，设备出现后会实时更新信号强度。", "Listening for nearby BLE advertisements; signal strength updates live as devices appear."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !bluetooth.devices.isEmpty {
                Text(L("上次扫描保留的设备，进入页面可继续实时监听。", "Devices kept from the last scan. Open the page to resume live listening."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                devicePreview
            } else {
                Text(bluetooth.availability == .poweredOff || bluetooth.availability == .unauthorized
                     ? bluetooth.availability.detail
                     : L("进入蓝牙页面后开始监听附近 BLE 设备的名称、厂商与信号强度。", "Open the Bluetooth page to listen for nearby BLE device names, vendors and signal strength."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var devicePreview: some View {
        HStack(spacing: 8) {
            ForEach(bluetooth.devices.prefix(2)) { device in
                HStack(spacing: 6) {
                    SignalBarsView(rssi: device.rssi, bluetooth: true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(device.displayName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        Text("\(device.rssi) dBm · \(device.companyLabel)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}

// MARK: - System strip

private struct DashboardSystemStrip: View {
    let action: () -> Void
    @Environment(SystemInfoViewModel.self) private var system
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            GlassCard(padding: 16, radius: 12) {
                if let snapshot = system.snapshot {
                    let hw = snapshot.hardware
                    let sw = snapshot.software
                    HStack(spacing: 16) {
                        IconBubble(symbol: "cpu", tint: Theme.blue, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(hw.modelName) · \(hw.chip)")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("\(hw.modelIdentifier) · \(sw.osName) \(sw.osVersion) (\(sw.osBuild))")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        spec(title: "CPU", value: L("\(hw.totalCores) 核", "\(hw.totalCores) cores"), detail: L("\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效", "\(hw.performanceCores)P + \(hw.efficiencyCores)E"))
                        specDivider
                        spec(title: "GPU", value: hw.gpuCores.map { L("\($0) 核", "\($0) cores") } ?? "—", detail: hw.architecture)
                        specDivider
                        spec(title: L("内存", "Memory"), value: ByteFormatter.memory(hw.memoryBytes), detail: L("统一内存", "Unified"))
                        specDivider
                        spec(title: L("存储", "Storage"), value: L(ByteFormatter.storage(hw.storageUsedBytes) + " 已用", ByteFormatter.storage(hw.storageUsedBytes) + " used"), detail: L("共 \(ByteFormatter.storage(hw.storageTotalBytes))", "of \(ByteFormatter.storage(hw.storageTotalBytes))"))
                        specDivider
                        spec(title: L("已运行", "Uptime"), value: DurationFormatter.uptime(sw.uptime), detail: sw.userName)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary.opacity(hovering ? 1 : 0.5))
                    }
                } else {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L("正在读取 Apple Silicon 硬件与 macOS 信息…", "Reading Apple Silicon hardware and macOS information…"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(height: 44)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.blue.opacity(hovering ? 0.3 : 0), lineWidth: 1.2)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .hoverScale(hovering, amount: 1.005)
    }

    private func spec(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(minWidth: 64, alignment: .leading)
    }

    private var specDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1, height: 32)
    }
}

