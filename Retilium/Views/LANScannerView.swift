import SwiftUI
import UniformTypeIdentifiers

struct LANScannerView: View {
    @Environment(LANScannerViewModel.self) private var model
    @State private var isInspectorPresented = false
    @State private var showSnapshotCompare = false
    @AppStorage("settings.viewMode.lan") private var viewModeRaw = CollectionViewMode.card.rawValue

    private var viewModeBinding: Binding<CollectionViewMode> {
        Binding(
            get: { CollectionViewMode(rawValue: viewModeRaw) ?? .card },
            set: { viewModeRaw = $0.rawValue }
        )
    }

    /// Outer width of the floating device-details sidebar (including its 8 pt outer margin).
    private let inspectorWidth: CGFloat = 396

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            // Fixed operation panel: title, interface/profile controls + inline summary, search/filter.
            VStack(alignment: .leading, spacing: 12) {
                header
                topControls
                filterBar
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    if model.localNetworkStatus == .denied {
                        localNetworkBanner
                    }
                    if let error = model.errorMessage {
                        ErrorBanner(message: error, tint: Theme.amber)
                    }
                    if let notice = model.actionNotice {
                        actionNoticeBanner(notice)
                    }
                    if model.isScanning, !model.devices.isEmpty, model.selectedInterface?.isSupported == true {
                        rescanProgress
                    }
                    content
                    if !model.isScanning, !model.offlineDevices.isEmpty {
                        offlineHistorySection
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: 1360, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
        }
        .inspectorSidebar(isPresented: isInspectorPresented, width: inspectorWidth, onDismiss: closeInspector) {
            DeviceInspectorView()
                .environment(model)
        }
        .task {
            await model.onAppear()
        }
        .onChange(of: model.selectedDeviceID) { _, newValue in
            updateInspector(presented: newValue != nil)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    toggleInspector()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help(isInspectorPresented ? L("隐藏设备详情侧边栏", "Hide the device details sidebar") : L("展开设备详情侧边栏", "Show the device details sidebar"))
                .accessibilityLabel(L("设备详情", "Device Details"))
            }
        }
        .sheet(isPresented: $showSnapshotCompare) {
            SnapshotCompareView()
                .environment(model)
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
        model.selectDevice(nil)
    }

    // MARK: Quick action notice

    private func actionNoticeBanner(_ message: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                model.actionNotice = nil
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.20), lineWidth: 1))
    }

    // MARK: Local Network permission banner

    private var localNetworkBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            IconBubble(symbol: "network.slash", tint: Theme.rose, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("本地网络权限已关闭，无法发现局域网设备", "Local Network Access Is Off; LAN Devices Are Hidden"))
                    .font(.system(size: 13, weight: .semibold))
                Text(L("macOS 正在阻止 Retilium 访问本地网络。请在“系统设置 › 隐私与安全性 › 本地网络”中允许 Retilium；返回应用后会自动重新检测并重新扫描。", "macOS is blocking Retilium from accessing the local network. Allow Retilium in System Settings › Privacy & Security › Local Network; when you return, Retilium re-checks and scans again automatically."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            HStack(spacing: 8) {
                Button {
                    model.refreshLocalNetworkPermission()
                } label: {
                    Label(L("重新检测", "Re-check"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle(compact: true, tint: Theme.rose))
                Button {
                    openLocalNetworkPrivacySettings()
                } label: {
                    Label(L("打开系统设置", "Open System Settings"), systemImage: "gearshape")
                }
                .buttonStyle(SecondaryButtonStyle(compact: true, tint: Theme.rose))
            }
            .fixedSize()
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.rose.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.rose.opacity(0.20), lineWidth: 1))
    }

    // MARK: Header

    private var header: some View {
        @Bindable var model = model
        return PageHeader(title: L("局域网扫描", "LAN Scan"), subtitle: headerSubtitle, symbol: AppSection.lan.symbol) {
                HStack(spacing: 9) {
                    ViewModeToggle(mode: viewModeBinding, tint: Theme.accent)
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
                    exportMenu

                    Button {
                        model.clearResults()
                    } label: {
                        Label(L("清除结果", "Clear Results"), systemImage: "trash")
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .disabled(model.devices.isEmpty && model.lastScan == nil && !model.isScanning)
                    .help(L("清除当前扫描结果，保留自定义名称与选项", "Clear the current scan results; custom names and options are kept"))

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
    }

    private var exportMenu: some View {
        Menu {
            Button {
                exportLAN(.csv)
            } label: {
                Label(LANExportFormat.csv.title, systemImage: "tablecells")
            }
            Button {
                exportLAN(.json)
            } label: {
                Label(LANExportFormat.json.title, systemImage: "curlybraces")
            }
            Divider()
            Button {
                model.saveCurrentSnapshot()
            } label: {
                Label(L("保存当前快照", "Save Current Snapshot"), systemImage: "camera.aperture")
            }
            .disabled(model.lastScan == nil || model.devices.isEmpty)
            Button {
                showSnapshotCompare = true
            } label: {
                Label(L("对比历史快照…", "Compare Snapshots…"), systemImage: "rectangle.split.2x1")
            }
            .disabled(model.snapshots.isEmpty)
        } label: {
            Label(L("导出", "Export"), systemImage: "square.and.arrow.up")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.filteredDevices.isEmpty && model.snapshots.isEmpty)
        .help(L("导出当前筛选后的设备列表（CSV / JSON），或保存 / 对比扫描快照", "Export the currently filtered device list (CSV / JSON), or save / compare scan snapshots"))
    }

    private func exportLAN(_ format: LANExportFormat) {
        let devices = model.filteredDevices
        guard !devices.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let panel = NSSavePanel()
        panel.title = L("导出局域网扫描结果", "Export LAN Scan Results")
        panel.nameFieldStringValue = "Retilium-LAN-\(stamp).\(format.fileExtension)"
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let scannedAt = model.lastScan?.scannedAt
            let interface = model.selectedInterface
            let data: Data
            if format == .csv {
                data = Data(LANExporter.csv(devices: devices, scannedAt: scannedAt, interface: interface).utf8)
            } else {
                data = try LANExporter.jsonData(devices: devices, scannedAt: scannedAt, interface: interface)
            }
            try data.write(to: url, options: .atomic)
            model.notifyAction(L("已导出 \(devices.count) 台设备到 \(url.lastPathComponent)", "Exported \(devices.count) devices to \(url.lastPathComponent)"))
        } catch {
            model.notifyAction(L("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)"))
        }
    }

    private var headerSubtitle: String {
        if model.isScanning {
            return model.progressMessage.isEmpty ? L("正在扫描局域网…", "Scanning LAN…") : model.progressMessage
        }
        if let scan = model.lastScan {
            return L("\(scan.interface.title) · \(scan.interface.network.networkString)/\(scan.interface.network.prefixLength) · 发现 \(model.devices.count) 台设备，耗时 \(String(format: "%.1f", scan.duration)) 秒", "\(scan.interface.title) · \(scan.interface.network.networkString)/\(scan.interface.network.prefixLength) · \(model.devices.count) devices found in \(String(format: "%.1f", scan.duration)) s")
        }
        if model.interfaces.isEmpty {
            return L("正在检测可用的网络接口…", "Detecting available network interfaces…")
        }
        return L("快速发现局域网设备、Bonjour 服务与开放端口，所有探测均在本机完成。", "Discover LAN devices, Bonjour services and open ports. All probes run locally.")
    }

    private var topControls: some View {
        @Bindable var model = model
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                interfacePicker
                hostCountBadge
                inlineSummary
                Spacer(minLength: 4)
                profileSelector
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    interfacePicker
                    hostCountBadge
                    Spacer(minLength: 4)
                    profileSelector
                }
                inlineSummary
            }
        }
    }

    private var interfacePicker: some View {
        @Bindable var model = model
        return HStack(spacing: 7) {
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
            .frame(maxWidth: 230)
            .disabled(model.interfaces.isEmpty)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
    }

    @ViewBuilder
    private var hostCountBadge: some View {
        if let selected = model.selectedInterface {
            Text(L("\(selected.hostCount) 台主机", "\(selected.hostCount) hosts"))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.primary.opacity(0.05)))
                .fixedSize()
        }
    }

    private var profileSelector: some View {
        @Bindable var model = model
        return HStack(spacing: 3) {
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
                    .padding(.horizontal, 9)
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
        .fixedSize()
    }

    private var inlineSummary: some View {
        HStack(spacing: 8) {
            inlineStat(L("设备", "Devices"), value: "\(model.devices.count)")
            summaryDivider
            inlineStat(L("开放端口", "Open Ports"), value: "\(model.totalOpenPorts)")
            summaryDivider
            inlineStat("Bonjour", value: "\(model.devices.reduce(0) { $0 + $1.bonjourServices.count })")
            summaryDivider
            inlineStat(L("耗时", "Time"), value: model.lastScan.map { String(format: "%.2f s", $0.duration) } ?? "—")
            let newCount = model.devices.filter { model.newDeviceKeys.contains($0.aliasKey) }.count
            if newCount > 0 {
                summaryDivider
                inlineStat(L("新设备", "New"), value: "\(newCount)")
            }
        }
        .fixedSize()
    }

    // MARK: Offline known devices

    private var offlineHistorySection: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(L("本次未发现的历史设备", "Known Devices Not Seen in This Scan"))
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(model.offlineDevices.count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                    Spacer(minLength: 8)
                    Button(L("清空历史记录", "Clear History")) {
                        model.clearDeviceHistory()
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .help(L("清空所有已知设备记录（不影响自定义名称与当前结果）", "Clear all known-device records (custom names and current results are kept)"))
                }
                ForEach(Array(model.offlineDevices.prefix(12).enumerated()), id: \.element.id) { index, record in
                    if index > 0 { Divider().opacity(0.5) }
                    HStack(spacing: 8) {
                        Image(systemName: "circle.dashed")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary.opacity(0.7))
                        Text(record.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Text(record.lastIP)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.accent)
                        if let mac = record.macAddress {
                            Text(mac)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(L("上次发现 \(TimestampFormatter.dateTime(record.lastSeen)) · 累计 \(record.seenCount) 次", "Last seen \(TimestampFormatter.dateTime(record.lastSeen)) · seen \(record.seenCount)×"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button {
                            model.forgetDeviceFromHistory(record.key)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("从历史记录中移除", "Remove from history"))
                    }
                }
                if model.offlineDevices.count > 12 {
                    Text(L("还有 \(model.offlineDevices.count - 12) 台历史设备未显示", "\(model.offlineDevices.count - 12) more known devices not shown"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func inlineStat(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
        }
        .lineLimit(1)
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
            deviceContent
        }
    }

    private var scanningHero: some View {
        HeroCard(padding: 22) {
            ScanningHeroContent(model: model)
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

    private var summaryDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1, height: 16)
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

            watchMenu

            Toggle(L("包含本机", "Include This Mac"), isOn: $model.includeLocalHosts)
                .toggleStyle(.checkbox)
                .font(.system(size: 12.5, weight: .medium))
                .fixedSize()
                .help(L("在扫描结果中显示这台 Mac 在当前子网中的地址（默认开启，自动记住）", "Show this Mac's own addresses on the scanned subnet in results (on by default, remembered)"))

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

    /// Auto-scan watch mode menu: toggle, interval and change notifications.
    private var watchMenu: some View {
        @Bindable var model = model
        return Menu {
            Toggle(L("自动定时扫描", "Automatic Rescan"), isOn: $model.autoScanEnabled)
            if model.autoScanEnabled {
                Picker(L("扫描间隔", "Interval"), selection: $model.autoScanInterval) {
                    ForEach(AutoScanInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                Divider()
                Toggle(L("发现变化时发送通知", "Notify on Changes"), isOn: $model.notifyOnChanges)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.autoScanEnabled ? "dot.radiowaves.left.and.right" : "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(model.autoScanEnabled ? Theme.accent : Color.secondary)
                Text(model.autoScanEnabled
                     ? L("监测中 · \(model.autoScanInterval.shortTitle)", "Watching · \(model.autoScanInterval.shortTitle)")
                     : L("自动监测", "Watch"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(model.autoScanEnabled ? Theme.accent.opacity(0.12) : Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(model.autoScanEnabled ? Theme.accent.opacity(0.25) : Color.primary.opacity(0.07), lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("定时自动重新扫描局域网，并在出现新设备或新端口时发送本地通知", "Rescan the LAN periodically and send a local notification when devices or ports change"))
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
            } else if model.localNetworkStatus == .denied {
                GlassCard {
                    EmptyStateView(
                        symbol: "network.slash",
                        title: L("无法访问本地网络", "Local Network Access Is Off"),
                        message: L("请在“系统设置 › 隐私与安全性 › 本地网络”中允许 Retilium，然后点击“重新检测”。授权后会自动重新扫描。", "Allow Retilium in System Settings › Privacy & Security › Local Network, then click “Re-check”. Scanning resumes automatically after access is granted."),
                        actionTitle: L("打开系统设置", "Open System Settings"),
                        action: { openLocalNetworkPrivacySettings() }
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
        } else if viewModeBinding.wrappedValue == .list {
            LazyVStack(spacing: 8) {
                ForEach(model.filteredDevices) { device in
                    LANDeviceListRow(device: device, isSelected: model.selectedDeviceID == device.ip) {
                        model.selectDevice(device.ip)
                    }
                    .contextMenu {
                        DeviceContextMenu(device: device)
                    }
                }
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
                    .contextMenu {
                        DeviceContextMenu(device: device)
                    }
                }
            }
        }
    }
}

// MARK: - Scanning hero content

private struct ScanningHeroContent: View {
    let model: LANScannerViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }

    var body: some View {
        HStack(spacing: 24) {
            RadarSweepView(tint: hero.accent, period: 2.4)
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    LiveWaveIndicator(tint: hero.accent)
                    Text(L("正在扫描局域网", "Scanning LAN")).font(.system(size: 12, weight: .semibold)).foregroundStyle(hero.accent)
                }
                Text(model.selectedInterface.map { "\($0.title) · \($0.network.networkString)/\($0.network.prefixLength)" } ?? L("局域网", "LAN"))
                    .font(.display(25, .bold))
                    .foregroundStyle(hero.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(model.progressMessage.isEmpty ? L("正在准备探测…", "Preparing probes…") : model.progressMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hero.secondaryText)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(hero.track)
                            Capsule()
                                .fill(hero.accent)
                                .frame(width: max(8, proxy.size.width * min(max(model.progress, 0.02), 1)))
                        }
                    }
                    .frame(height: 8)
                    Text("\(Int(model.progress * 100))%")
                        .font(.display(17, .bold))
                        .monospacedDigit()
                        .foregroundStyle(hero.primaryText)
                        .frame(width: 52, alignment: .trailing)
                }

                HStack(spacing: 7) {
                    TagView(text: "ICMP", color: hero.tagColor, icon: "wave.3.right")
                    TagView(text: "ARP", color: hero.tagColor, icon: "arrow.triangle.branch")
                    TagView(text: "TCP", color: hero.tagColor, icon: "cable.connector")
                    TagView(text: "Bonjour", color: hero.tagColor, icon: "bonjour")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Device card

struct LANDeviceCard: View {
    let device: DiscoveredDevice
    let isSelected: Bool
    let action: () -> Void

    @Environment(LANScannerViewModel.self) private var model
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
                            HStack(spacing: 5) {
                                Text(device.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                                // Keep compact tags here so the device name never truncates; the
                                // gateway role is already reflected by the kind label below.
                                if device.isLocal {
                                    TagView(text: L("本机", "This Mac"), color: Theme.accent, icon: "desktopcomputer")
                                }
                                if model.isNewDevice(device) {
                                    TagView(text: L("新", "New"), color: Theme.green, icon: "sparkles")
                                } else if model.isReturningDevice(device) {
                                    TagView(text: L("回归", "Back"), color: Theme.blue, icon: "arrow.uturn.left")
                                }
                            }
                            HStack(spacing: 5) {
                                Text(device.ip)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.accent)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if device.isLocal, let iface = device.localInterfaceName {
                                    Text("· \(iface)")
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.accent.opacity(0.9))
                                        .lineLimit(1)
                                }
                                if let hostname = device.secondaryHostname {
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

// MARK: - Device list row

private struct LANDeviceListRow: View {
    let device: DiscoveredDevice
    let isSelected: Bool
    let action: () -> Void
    @Environment(LANScannerViewModel.self) private var model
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
            GlassCard(padding: 12, radius: 12) {
                HStack(spacing: 12) {
                    IconBubble(symbol: device.kind.symbolName, tint: tint, size: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(device.displayName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if device.isLocal {
                                TagView(text: L("本机", "This Mac"), color: Theme.accent, icon: "desktopcomputer")
                            }
                            if device.isGateway {
                                TagView(text: L("网关", "Gateway"), color: Theme.amber, icon: "arrow.triangle.branch")
                            }
                            if model.isNewDevice(device) {
                                TagView(text: L("新设备", "New"), color: Theme.green, icon: "sparkles")
                            } else if model.isReturningDevice(device) {
                                TagView(text: L("重新上线", "Back"), color: Theme.blue, icon: "arrow.uturn.left")
                            }
                        }
                        HStack(spacing: 5) {
                            Text(device.ip)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            if device.isLocal, let iface = device.localInterfaceName {
                                Text("· \(iface)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Theme.accent.opacity(0.9))
                                    .lineLimit(1)
                            }
                            Text(device.kind.label)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let vendor = device.vendor {
                                Text("· \(vendor)")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if let hostname = device.secondaryHostname {
                                Text("· \(hostname)")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 5) {
                        if device.bonjourServices.isEmpty {
                            Color.clear.frame(width: 1, height: 12)
                        } else {
                            Image(systemName: "bonjour")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Theme.blue)
                            Text(device.bonjourServices.map(\.friendlyType).uniqued().prefix(2).joined(separator: " · "))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if device.bonjourServices.count > 2 {
                                Text("+\(device.bonjourServices.count - 2)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: 150, alignment: .leading)

                    HStack(spacing: 5) {
                        if device.openPorts.isEmpty {
                            Text("—")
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
                        Spacer(minLength: 0)
                    }
                    .frame(width: 176, alignment: .leading)

                    Group {
                        if let latency = device.latencyMS {
                            HStack(spacing: 3) {
                                Image(systemName: "bolt.fill").font(.system(size: 8.5, weight: .bold))
                                Text(String(format: "%.1f ms", latency))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            }
                            .foregroundStyle(latency < 10 ? Theme.green : Theme.amber)
                        } else {
                            Text("—")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 68, alignment: .trailing)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary.opacity(hovering || isSelected ? 0.9 : 0.35))
                        .frame(width: 10)
                }
                .frame(minHeight: 34)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.85) : Theme.accent.opacity(hovering ? 0.28 : 0), lineWidth: isSelected ? 1.5 : 1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}


// MARK: - Device context menu

/// Shared right-click actions for LAN device cards and rows.
struct DeviceContextMenu: View {
    let device: DiscoveredDevice
    @Environment(LANScannerViewModel.self) private var model

    var body: some View {
        Button {
            model.selectDevice(device.ip)
        } label: {
            Label(L("查看详情", "Inspect"), systemImage: "sidebar.right")
        }

        Divider()

        Button {
            copyToPasteboard(device.ip)
            model.notifyAction(L("已复制 IP 地址 \(device.ip)", "Copied IP address \(device.ip)"))
        } label: {
            Label(L("复制 IP 地址", "Copy IP Address"), systemImage: "doc.on.doc")
        }

        if let mac = device.macAddress {
            Button {
                copyToPasteboard(mac)
                model.notifyAction(L("已复制 MAC 地址 \(mac)", "Copied MAC address \(mac)"))
            } label: {
                Label(L("复制 MAC 地址", "Copy MAC Address"), systemImage: "number")
            }
        }

        Button {
            copyToPasteboard(DeviceActionLinks.summary(for: device))
            model.notifyAction(L("已复制设备摘要", "Copied device summary"))
        } label: {
            Label(L("复制设备摘要", "Copy Device Summary"), systemImage: "doc.on.clipboard")
        }

        if let url = DeviceActionLinks.webURL(for: device) {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Label(L("在浏览器中打开 Web 界面", "Open Web Interface"), systemImage: "safari")
            }
        }

        if let url = DeviceActionLinks.fileShareURL(for: device) {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Label(L("打开文件共享", "Open File Sharing"), systemImage: "folder")
            }
        }

        Button {
            copyToPasteboard(DeviceActionLinks.sshCommand(for: device))
            model.notifyAction(L("已复制 SSH 命令", "Copied SSH command"))
        } label: {
            Label(L("复制 SSH 命令", "Copy SSH Command"), systemImage: "terminal")
        }

        if let mac = device.macAddress, !device.isLocal {
            Divider()
            Button {
                Task { await model.wakeOnLAN(device.ip) }
            } label: {
                Label(L("网络唤醒 (Wake on LAN) · \(mac)", "Wake on LAN · \(mac)"), systemImage: "power")
            }
        }
    }
}
