import SwiftUI

struct LANScannerView: View {
    @Environment(LANScannerViewModel.self) private var model

    private var inspectorPresented: Binding<Bool> {
        Binding(
            get: { model.selectedDeviceID != nil },
            set: { newValue in
                if !newValue { model.selectDevice(nil) }
            }
        )
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 14)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    if let error = model.errorMessage {
                        ErrorBanner(message: error, tint: Theme.amber)
                    }
                    content
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 32)
                .frame(maxWidth: 1360, alignment: .leading)
            }
        }
        .defaultScrollAnchor(.top)
        .inspector(isPresented: inspectorPresented) {
            DeviceInspectorView()
                .environment(model)
                .inspectorColumnWidth(min: 340, ideal: 392, max: 480)
        }
        .task {
            await model.onAppear()
        }
    }

    // MARK: Header

    private var header: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: L("局域网扫描", "LAN Scan"), subtitle: headerSubtitle, symbol: AppSection.lan.symbol) {
                HStack(spacing: 9) {
                    if model.isScanning {
                        HStack(spacing: 6) {
                            LiveWaveIndicator(tint: Theme.accent)
                            Text("\(Int(model.progress * 100))%")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Theme.accent.opacity(0.10)))
                    }
                    Button {
                        if model.isScanning {
                            model.cancelScan()
                        } else {
                            model.startScan()
                        }
                    } label: {
                        Label(model.isScanning ? L("取消扫描", "Cancel Scan") : L("重新扫描", "Scan Again"), systemImage: model.isScanning ? "stop.fill" : "arrow.clockwise")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: model.isScanning ? Theme.rose : Theme.accent))
                    .disabled(model.selectedInterface?.isSupported != true)
                    .keyboardShortcut("r", modifiers: [.command])
                    .help(model.isScanning ? L("取消当前扫描", "Cancel the current scan") : L("重新扫描所选子网（⌘R）", "Rescan the selected subnet (⌘R)"))
                }
            }

            controlBar
        }
    }

    private var headerSubtitle: String {
        if model.isScanning {
            return model.progressMessage.isEmpty ? L("正在扫描局域网…", "Scanning LAN…") : model.progressMessage
        }
        if let scan = model.lastScan {
            return L("\(scan.interface.title) · \(scan.interface.network.networkString)/\(scan.interface.network.prefixLength) · 发现 \(scan.devices.count) 台设备，耗时 \(String(format: "%.1f", scan.duration)) 秒", "\(scan.interface.title) · \(scan.interface.network.networkString)/\(scan.interface.network.prefixLength) · \(scan.devices.count) devices found in \(String(format: "%.1f", scan.duration)) s")
        }
        if model.interfaces.isEmpty {
            return L("正在检测可用的网络接口…", "Detecting available network interfaces…")
        }
        return L("快速发现局域网设备、Bonjour 服务与开放端口，所有探测均在本机完成。", "Discover LAN devices, Bonjour services and open ports. All probes run locally.")
    }

    private var controlBar: some View {
        @Bindable var model = model
        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "network")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Picker(L("网络接口", "Interface"), selection: Binding(
                    get: { model.selectedInterfaceID ?? "" },
                    set: { model.selectInterface($0) }
                )) {
                    ForEach(model.interfaces) { iface in
                        Text("\(iface.title) · \(iface.name) · \(iface.network.cidr)").tag(iface.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 290)
                .disabled(model.interfaces.isEmpty)
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))

            if let selected = model.selectedInterface {
                Text(L("\(selected.hostCount) 台主机", "\(selected.hostCount) hosts"))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.primary.opacity(0.05)))
            }

            Spacer(minLength: 6)

            HStack(spacing: 3) {
                ForEach(ScanProfile.allCases) { profile in
                    let selected = model.profile == profile
                    Button {
                        model.profile = profile
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: profile.symbolName).font(.system(size: 10.5, weight: .semibold))
                            Text(profile.title).font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background {
                            if selected {
                                Capsule().fill(Theme.accent)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(profile.subtitle)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
            .disabled(model.isScanning)
            .opacity(model.isScanning ? 0.65 : 1)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if model.isScanning && model.devices.isEmpty {
            scanningHero
            scanExplainer
        } else if model.interfaces.isEmpty {
            GlassCard {
                EmptyStateView(
                    symbol: "network.slash",
                    title: L("没有可扫描的网络接口", "No Scannable Network Interfaces"),
                    message: L("请先连接 Wi-Fi 或以太网。Retilium 会自动忽略回环、隧道和点对点接口。", "Connect to Wi-Fi or Ethernet first. Retilium automatically ignores loopback, tunnel and point-to-point interfaces."),
                    actionTitle: L("重新检测接口", "Detect Interfaces Again")
                ) {
                    Task { await model.reloadInterfaces() }
                }
            }
        } else if model.selectedInterface?.isSupported == false {
            GlassCard {
                EmptyStateView(
                    symbol: "exclamationmark.triangle",
                    title: L("子网过大，无法快速扫描", "Subnet Too Large to Scan Quickly"),
                    message: L("当前接口的子网包含 \(model.selectedInterface?.hostCount ?? 0) 台主机。请切换到 /20 或更小的子网（最多 4094 台主机）。", "This interface's subnet contains \(model.selectedInterface?.hostCount ?? 0) hosts. Choose a /20 or smaller subnet (up to 4094 hosts).")
                )
            }
        } else {
            summaryStrip
            if model.isScanning {
                rescanProgress
            }
            filterBar
            deviceContent
        }
    }

    private var scanningHero: some View {
        HeroCard(padding: 22) {
            HStack(spacing: 24) {
                RadarSweepView(tint: Theme.accentBright, period: 2.4)
                    .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 7) {
                        LiveWaveIndicator(tint: Theme.accentBright)
                        Text(L("正在扫描局域网", "Scanning LAN")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accentBright)
                    }
                    Text(model.selectedInterface.map { "\($0.title) · \($0.network.networkString)/\($0.network.prefixLength)" } ?? L("局域网", "LAN"))
                        .font(.display(25, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(model.progressMessage.isEmpty ? L("正在准备探测…", "Preparing probes…") : model.progressMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)

                    HStack(spacing: 10) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule()
                                    .fill(Theme.accentBright)
                                    .frame(width: max(8, proxy.size.width * min(max(model.progress, 0.02), 1)))
                            }
                        }
                        .frame(height: 8)
                        Text("\(Int(model.progress * 100))%")
                            .font(.display(17, .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(width: 52, alignment: .trailing)
                    }

                    HStack(spacing: 7) {
                        TagView(text: "ICMP", color: .white, icon: "wave.3.right")
                        TagView(text: "ARP", color: .white, icon: "arrow.triangle.branch")
                        TagView(text: "TCP", color: .white, icon: "cable.connector")
                        TagView(text: "Bonjour", color: .white, icon: "bonjour")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var scanExplainer: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 520), spacing: 14)], alignment: .leading, spacing: 14) {
            explainerCard(symbol: "arrow.triangle.branch", tint: Theme.accent, title: L("二层邻居探测", "Layer-2 Neighbor Discovery"), detail: L("UDP 触发 ARP 解析并读取内核邻居表，发现不响应 ICMP 的静默设备。", "UDP traffic triggers ARP resolution and the kernel neighbor table reveals silent devices that ignore ICMP."))
            explainerCard(symbol: "wave.3.right", tint: Theme.blue, title: L("并发 ICMP + TCP", "Concurrent ICMP + TCP"), detail: L("单 Socket 批量 Echo 与数百路非阻塞连接同时进行，快速定位存活主机与开放端口。", "Batch ICMP echo on a single socket runs alongside hundreds of non-blocking connects to find live hosts and open ports quickly."))
            explainerCard(symbol: "bonjour", tint: Theme.violet, title: L("Bonjour 服务解析", "Bonjour Resolution"), detail: L("枚举 mDNS 服务类型并解析实例与地址，为设备补全友好名称与 AirPlay、打印等服务。", "Enumerates mDNS service types and resolves instances and addresses to add friendly names plus AirPlay, printing and other services."))
        }
    }

    private func explainerCard(symbol: String, tint: Color, title: String, detail: String) -> some View {
        GlassCard(padding: 15, radius: 12) {
            VStack(alignment: .leading, spacing: 8) {
                IconBubble(symbol: symbol, tint: tint, size: 32)
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var summaryStrip: some View {
        GlassCard(padding: 13, radius: 12) {
            HStack(spacing: 10) {
                summaryTile(symbol: "point.3.connected.trianglepath.dotted", tint: Theme.accent, label: L("设备", "Devices"), value: "\(model.devices.count)", unit: L("台", ""))
                summaryDivider
                summaryTile(symbol: "cable.connector", tint: Theme.violet, label: L("开放端口", "Open Ports"), value: "\(model.totalOpenPorts)", unit: L("个", ""))
                summaryDivider
                summaryTile(symbol: "bonjour", tint: Theme.blue, label: L("Bonjour 服务", "Bonjour Services"), value: "\(model.devices.reduce(0) { $0 + $1.bonjourServices.count })", unit: L("项", ""))
                summaryDivider
                summaryTile(symbol: "clock", tint: Theme.amber, label: L("扫描耗时", "Scan Time"), value: model.lastScan.map { String(format: "%.2f", $0.duration) } ?? "—", unit: L("秒", "s"))
            }
        }
    }

    private func summaryTile(symbol: String, tint: Color, label: String, value: String, unit: String) -> some View {
        HStack(spacing: 9) {
            IconBubble(symbol: symbol, tint: tint, size: 31)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.display(17, .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1, height: 30)
    }

    private var rescanProgress: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                LiveWaveIndicator(tint: Theme.accent)
                Text(model.progressMessage.isEmpty ? L("正在重新扫描…", "Rescanning…") : model.progressMessage)
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text("\(Int(model.progress * 100))%")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
            }
            ProgressPill(progress: model.progress, tint: Theme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.18), lineWidth: 1))
    }

    private var filterBar: some View {
        @Bindable var model = model
        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                TextField(L("搜索名称、IP、MAC、端口或服务…", "Search name, IP, MAC, port or service…"), text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !model.searchText.isEmpty {
                    Button {
                        model.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))

            Toggle(L("仅有开放端口", "Open Ports Only"), isOn: $model.onlyWithOpenPorts)
                .toggleStyle(.checkbox)
                .font(.system(size: 12.5, weight: .medium))
                .fixedSize()

            HStack(spacing: 5) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                Picker(L("排序", "Sort"), selection: $model.sortMode) {
                    ForEach(DeviceSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 120)
            }
            .padding(.leading, 9)
            .padding(.trailing, 2)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))

            Text("\(model.filteredDevices.count) / \(model.devices.count)")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var deviceContent: some View {
        if model.devices.isEmpty {
            if model.isScanning {
                EmptyView()
            } else if model.lastScan == nil {
                GlassCard {
                    EmptyStateView(
                        symbol: "network",
                        title: L("尚未完成扫描", "Scan Not Completed"),
                        message: L("上一次扫描已取消或尚未开始。点击“开始扫描”发现局域网中的设备、Bonjour 服务与开放端口。", "The previous scan was cancelled or has not started. Click “Start Scan” to discover LAN devices, Bonjour services and open ports."),
                        actionTitle: L("开始扫描", "Start Scan"),
                        action: { model.startScan() }
                    )
                }
            } else {
                GlassCard {
                    EmptyStateView(
                        symbol: "wifi.slash",
                        title: L("未发现局域网设备", "No LAN Devices Found"),
                        message: L("请确认设备与 Mac 连接到同一子网，且路由器未开启 AP 隔离。也可以尝试切换到“深度”模式后重新扫描。", "Make sure the devices and your Mac are on the same subnet and AP isolation is disabled on the router. You can also try switching to “Deep” mode and scanning again."),
                        actionTitle: L("重新扫描", "Scan Again"),
                        action: { model.startScan() }
                    )
                }
            }
        } else if model.filteredDevices.isEmpty {
            GlassCard {
                EmptyStateView(
                    symbol: "magnifyingglass",
                    title: L("没有匹配的设备", "No Matching Devices"),
                    message: L("当前搜索或筛选条件下没有设备。", "No devices match the current search or filter."),
                    actionTitle: L("清除筛选", "Clear Filters"),
                    action: {
                        model.searchText = ""
                        model.onlyWithOpenPorts = false
                    }
                )
            }
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 292, maximum: 520), spacing: 14)],
                spacing: 14
            ) {
                ForEach(model.filteredDevices) { device in
                    LANDeviceCard(device: device, isSelected: model.selectedDeviceID == device.ip) {
                        model.selectDevice(device.ip)
                    }
                }
            }
        }
    }
}

// MARK: - Device card

struct LANDeviceCard: View {
    let device: DiscoveredDevice
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    private var tint: Color {
        switch device.kind {
        case .router: Theme.amber
        case .computer: Theme.blue
        case .phone, .tablet: Theme.accent
        case .printer: Theme.violet
        case .tv, .speaker: Theme.rose
        case .nas: Theme.green
        case .iot: Theme.amber
        case .unknown: Color.secondary
        }
    }

    var body: some View {
        Button(action: action) {
            GlassCard(padding: 15, radius: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        IconBubble(symbol: device.kind.symbolName, tint: tint, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(device.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if device.isGateway {
                                    TagView(text: L("网关", "Gateway"), color: Theme.amber, icon: "arrow.triangle.branch")
                                }
                            }
                            HStack(spacing: 5) {
                                Text(device.ip)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.accent)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if let hostname = device.hostname, hostname.lowercased() != device.displayName.lowercased() {
                                    Text("· \(hostname)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 3) {
                            if let latency = device.latencyMS {
                                HStack(spacing: 3) {
                                    Image(systemName: "bolt.fill").font(.system(size: 8.5, weight: .bold))
                                    Text(String(format: "%.1f ms", latency))
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                }
                                .foregroundStyle(latency < 10 ? Theme.green : Theme.amber)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary.opacity(hovering || isSelected ? 0.9 : 0.35))
                        }
                    }

                    // Identity line: vendor / MAC or Bonjour summary.
                    HStack(spacing: 6) {
                        TagView(text: device.kind.label, color: tint)
                        if let vendor = device.vendor {
                            TagView(text: vendor, color: .secondary, icon: "building.2")
                        }
                        if device.bonjourServices.isEmpty, let mac = device.macAddress {
                            Text(mac)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }

                    // Always reserve the same height for the Bonjour row so every card in a grid
                    // row keeps its identity line, divider and port row aligned.
                    HStack(spacing: 5) {
                        if device.bonjourServices.isEmpty {
                            Color.clear.frame(width: 1, height: 12)
                        } else {
                            Image(systemName: "bonjour")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Theme.blue)
                            Text(device.bonjourServices.map(\.friendlyType).uniqued().prefix(3).joined(separator: " · "))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if device.bonjourServices.count > 3 {
                                Text("+\(device.bonjourServices.count - 3)").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: 16, alignment: .leading)

                    Divider().opacity(0.55)

                    HStack(spacing: 5) {
                        if device.openPorts.isEmpty {
                            Text(L("未发现常用开放端口", "No common open ports found"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(device.sortedPorts.prefix(4)) { port in
                                Text(verbatim: "\(port.port)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.accent.opacity(0.11)))
                                    .help("\(port.port) · \(port.displayService)")
                            }
                            if device.openPorts.count > 4 {
                                Text("+\(device.openPorts.count - 4)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2.5)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                            }
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            ForEach(DiscoveryMethod.allCases, id: \.self) { method in
                                if device.discoveryMethods.contains(method) {
                                    Text(method.rawValue)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(device.discoveryMethods.contains(method) ? Color.secondary : Color.clear)
                                        .opacity(0.85)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 136, maxHeight: .infinity, alignment: .topLeading)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.85) : Theme.accent.opacity(hovering ? 0.28 : 0), lineWidth: isSelected ? 1.5 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .hoverScale(hovering, amount: 1.008)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
