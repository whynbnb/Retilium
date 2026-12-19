import SwiftUI

struct DashboardView: View {
    @Binding var selection: AppSection?
    var onPreviewReport: () -> Void

    @Environment(SystemInfoViewModel.self) private var system
    @Environment(LANScannerViewModel.self) private var lan
    @Environment(LocalPortsViewModel.self) private var ports
    @Environment(WiFiViewModel.self) private var wifi
    @Environment(BluetoothScanner.self) private var bluetooth

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "网络概览",
                    subtitle: "本机网络、局域网设备、端口与无线信号，一眼掌握。",
                    symbol: AppSection.dashboard.symbol
                ) {
                    Button {
                        onPreviewReport()
                    } label: {
                        Label("快速查看报告", systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("使用 Quick Look 预览完整网络诊断报告（⇧⌘P）")
                }

                DashboardHeroCard(selection: $selection)
                statGrid
                DashboardSystemStrip { selection = .system }
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: 1320, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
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

    private var network: NetworkSnapshot? { system.network }
    private var primary: NetworkInterfaceInfo? { network?.primaryInterface }
    private var isOnline: Bool { !(network?.activeInterfaces.isEmpty ?? true) }

    var body: some View {
        HeroCard(padding: 24) {
            ZStack(alignment: .trailing) {
                RadarSweepView(tint: Theme.accentBright, opacity: 0.72, period: 5.2)
                    .frame(width: 250, height: 250)
                    .offset(x: 26, y: 0)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 8) {
                        HStack(spacing: 7) {
                            StatusDot(color: isOnline ? Theme.green : Color.white.opacity(0.45), pulsing: isOnline)
                            Text(statusTitle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.92))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))

                        if let primary {
                            Text("\(primary.kindLabel) · \(primary.name)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.62))
                        }
                        Spacer(minLength: 8)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("本机 IP 地址")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.55))
                        HStack(alignment: .center, spacing: 10) {
                            Text(primary?.primaryIPv4?.addressString ?? "—")
                                .font(.rounded(38, .bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .contentTransition(.numericText())
                            if let ip = primary?.primaryIPv4?.addressString {
                                Button {
                                    copyToPasteboard(ip)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.8))
                                        .frame(width: 28, height: 28)
                                        .background(Circle().fill(Color.white.opacity(0.10)))
                                }
                                .buttonStyle(.plain)
                                .help("复制本机 IP 地址")
                            }
                        }
                    }

                    if let snapshot = system.snapshot {
                        Text("\(snapshot.software.computerName) · \(snapshot.hardware.chip) · \(snapshot.hardware.modelName)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .lineLimit(1)
                    } else {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small).tint(.white)
                            Text("正在读取硬件与网络信息…")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.62))
                        }
                    }

                    Spacer(minLength: 2)

                    HStack(spacing: 0) {
                        heroMetric(symbol: "arrow.triangle.branch", label: "默认网关", value: network?.defaultGateway ?? "—")
                        heroDivider
                        heroMetric(symbol: "globe", label: "DNS 服务器", value: network?.dnsServers.first ?? "—")
                        heroDivider
                        heroMetric(symbol: "network", label: "子网", value: primary?.primaryIPv4.map { "\($0.networkString)/\($0.prefixLength)" } ?? "—")
                        heroDivider
                        heroMetric(symbol: "wifi", label: "Wi-Fi", value: wifi.current?.ssid ?? (wifi.current?.isPowerOn == false ? "已关闭" : (wifi.isConnected ? "已连接" : "—")))
                    }
                    .padding(.top, 2)
                }
                .padding(.trailing, 130)
            }
        }
    }

    private var statusTitle: String {
        guard let network else { return "正在检测网络…" }
        return network.activeInterfaces.isEmpty ? "未连接网络" : "网络已连接"
    }

    private func heroMetric(symbol: String, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
                Text(label).font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(Color.white.opacity(0.50))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: 32)
            .padding(.horizontal, 14)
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
            GlassCard(padding: 16, radius: 19) {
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
                .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(tint.opacity(hovering ? 0.35 : 0), lineWidth: 1.2)
            }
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
        DashboardStatCard(title: "Wi-Fi 信号", symbol: "wifi", tint: Theme.blue, action: action) {
            if let current = wifi.current {
                if !current.isPowerOn {
                    compactMessage(
                        symbol: "wifi.slash",
                        title: "Wi-Fi 已关闭",
                        detail: "在系统设置中打开 Wi-Fi 后即可查看实时信号。"
                    )
                } else if current.isAssociated {
                    HStack(alignment: .center, spacing: 14) {
                        SignalGaugeView(rssi: current.rssi, size: 66, onDark: false)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(current.ssid ?? "Wi-Fi 已连接")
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
                        Text(wifi.isLocationAuthorized ? "系统未提供网络名称" : "允许位置权限后显示网络名称（点击进入 Wi-Fi 页面）")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.amber)
                            .lineLimit(1)
                    }
                } else {
                    compactMessage(
                        symbol: "wifi.exclamationmark",
                        title: "Wi-Fi 未连接",
                        detail: "无线网卡已开启，但当前没有关联到任何网络。"
                    )
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取 Wi-Fi 状态…").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
            }
        }
    }

    private func channelLine(_ current: WiFiCurrent) -> String {
        var parts: [String] = []
        if let channel = current.channelNumber { parts.append("信道 \(channel)") }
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
        DashboardStatCard(title: "局域网设备", symbol: "point.3.connected.trianglepath.dotted", tint: Theme.accent, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = lan.hasAutoScanned || lan.isScanning
                Text(hasData ? "\(lan.devices.count)" : "未扫描")
                    .font(.rounded(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text("台设备")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if lan.isScanning {
                    HStack(spacing: 6) {
                        LiveWaveIndicator(tint: Theme.accent)
                        Text("扫描中 \(Int(lan.progress * 100))%")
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
                    Text(lan.progressMessage.isEmpty ? "正在探测主机与端口…" : lan.progressMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if lan.hasAutoScanned {
                HStack(spacing: 6) {
                    Text("开放端口 \(lan.totalOpenPorts) 个")
                    Text("·")
                    Text("\(lan.devices.filter { $0.macAddress != nil }.count) 台有 MAC 信息")
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                devicePreview
            } else {
                Text("尚未扫描。进入页面后会立即扫描局域网设备、服务与开放端口。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var devicePreview: some View {
        if lan.devices.isEmpty {
            Text("本次扫描未发现设备，可尝试切换网络接口或选择“深度”模式。")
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
        DashboardStatCard(title: "本机端口占用", symbol: "list.bullet.rectangle.portrait", tint: Theme.violet, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = ports.hasScanned || ports.isScanning
                Text(hasData ? "\(ports.entries.count)" : "未读取")
                    .font(.rounded(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text("个监听 / 绑定")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if ports.isScanning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("读取中…").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                } else if ports.hasScanned {
                    TagView(text: ports.isPrivileged ? "含系统进程" : "当前用户", color: ports.isPrivileged ? Theme.violet : .secondary, icon: ports.isPrivileged ? "lock.open.fill" : "person.fill")
                }
            }
            if ports.hasScanned {
                Text("TCP \(ports.tcpCount) · UDP \(ports.udpCount) · \(ports.processCount) 个进程")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                portPreview
            } else {
                Text("正在通过 lsof 读取本机正在监听的 TCP 端口与绑定的 UDP 端口。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var portPreview: some View {
        if ports.entries.isEmpty {
            Text("当前权限下没有发现监听端口。")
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
        DashboardStatCard(title: "低功耗蓝牙", symbol: "dot.radiowaves.left.and.right", tint: Theme.violet, action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                let hasData = bluetooth.isScanning || !bluetooth.devices.isEmpty
                Text(hasData ? "\(bluetooth.devices.count)" : "未扫描")
                    .font(.rounded(hasData ? 30 : 21, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hasData ? Color.primary : Color.secondary)
                if hasData {
                    Text("台 BLE 设备")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if bluetooth.isScanning {
                    HStack(spacing: 6) {
                        LiveWaveIndicator(tint: Theme.violet)
                        Text("监听中").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.violet)
                    }
                } else {
                    let idle = bluetooth.availability == .poweredOn || bluetooth.availability == .idle
                    TagView(text: idle ? "未扫描" : bluetooth.availability.title, color: idle ? Color.secondary : Theme.amber)
                }
            }

            if bluetooth.isScanning {
                if let strongest = bluetooth.devices.first {
                    Text("最强信号：\(strongest.displayName) · \(strongest.rssi) dBm")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    devicePreview
                } else {
                    Text("正在监听附近低功耗蓝牙广播，设备出现后会实时更新信号强度。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !bluetooth.devices.isEmpty {
                Text("上次扫描保留的设备，进入页面可继续实时监听。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                devicePreview
            } else {
                Text(bluetooth.availability == .poweredOff || bluetooth.availability == .unauthorized
                     ? bluetooth.availability.detail
                     : "进入蓝牙页面后开始监听附近 BLE 设备的名称、厂商与信号强度。")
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
            GlassCard(padding: 16, radius: 19) {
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
                        spec(title: "CPU", value: "\(hw.totalCores) 核", detail: "\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效")
                        specDivider
                        spec(title: "GPU", value: hw.gpuCores.map { "\($0) 核" } ?? "—", detail: hw.architecture)
                        specDivider
                        spec(title: "内存", value: ByteFormatter.memory(hw.memoryBytes), detail: "统一内存")
                        specDivider
                        spec(title: "存储", value: ByteFormatter.storage(hw.storageUsedBytes) + " 已用", detail: "共 \(ByteFormatter.storage(hw.storageTotalBytes))")
                        specDivider
                        spec(title: "已运行", value: DurationFormatter.uptime(sw.uptime), detail: sw.userName)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary.opacity(hovering ? 1 : 0.5))
                    }
                } else {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在读取 Apple Silicon 硬件与 macOS 信息…")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(height: 44)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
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

