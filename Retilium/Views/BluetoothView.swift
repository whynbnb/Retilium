import SwiftUI
import AppKit

struct BluetoothView: View {
    @Environment(BluetoothScanner.self) private var bluetooth
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter = BLEDeviceFilter()
    @State private var selectedDeviceID: UUID?
    @State private var isInspectorPresented = false
    @AppStorage("settings.viewMode.bluetooth") private var viewModeRaw = CollectionViewMode.card.rawValue

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }

    private var viewModeBinding: Binding<CollectionViewMode> {
        Binding(
            get: { CollectionViewMode(rawValue: viewModeRaw) ?? .card },
            set: { viewModeRaw = $0.rawValue }
        )
    }

    private var selectedDevice: BLEDevice? {
        guard let selectedDeviceID else { return nil }
        return bluetooth.devices.first { $0.id == selectedDeviceID }
    }

    private var filteredDevices: [BLEDevice] {
        bluetooth.devices.filter { filter.matches($0) }
    }

    private var vendorOptions: [String] {
        Array(Set(bluetooth.devices.compactMap(\.manufacturerName))).sorted()
    }

    private var serviceOptions: [String] {
        Array(Set(bluetooth.devices.flatMap(\.serviceUUIDs))).sorted {
            BluetoothCatalog.serviceName(uuid: $0).localizedStandardCompare(BluetoothCatalog.serviceName(uuid: $1)) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Fixed operation panel.
            PageHeader(
                title: L("蓝牙扫描", "Bluetooth Scan"),
                subtitle: L("实时监听附近低功耗蓝牙（BLE）设备的广播数据包、厂商信息与信号强度（RSSI）。", "Listen for nearby Bluetooth Low Energy (BLE) advertisements, manufacturer data and signal strength (RSSI)."),
                symbol: AppSection.bluetooth.symbol
            ) {
                HStack(spacing: 9) {
                    ViewModeToggle(mode: viewModeBinding, tint: Theme.violet)
                    Button {
                        bluetooth.restart()
                    } label: {
                        Label(L("重新开始", "Restart"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(!bluetooth.availability.canScan)
                    .help(L("清空当前列表并重新开始监听", "Clear the list and restart scanning"))

                    Button {
                        if bluetooth.isScanning || bluetooth.wantsScanning {
                            bluetooth.stopScanning()
                        } else {
                            bluetooth.startScanning()
                        }
                    } label: {
                        Label(bluetooth.isScanning ? L("停止扫描", "Stop Scanning") : L("开始扫描", "Start Scanning"), systemImage: bluetooth.isScanning ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: bluetooth.isScanning ? Theme.rose : Theme.violet))
                    .disabled(bluetooth.availability == .unauthorized || bluetooth.availability == .unsupported)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                    if bluetooth.availability == .poweredOn {
                        scanningHero
                    } else {
                        statusHero
                    }
                    Section {
                        VStack(alignment: .leading, spacing: 18) {
                            devicesContent
                            infoNote
                        }
                    } header: {
                        // Sticks to the top of the scroll area so filters stay reachable.
                        devicesHeader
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
            BluetoothInspectorView(device: selectedDevice)
        }
        .detailsSidebarToolbar(isPresented: isInspectorPresented) {
            toggleInspector()
        }
        .task {
            bluetooth.refreshFromSystem()
            bluetooth.startScanning()
        }
        .onDisappear {
            bluetooth.stopScanning()
        }
        .onChange(of: selectedDeviceID) { _, newValue in
            updateInspector(presented: newValue != nil)
        }
        .onChange(of: bluetooth.devices) { _, devices in
            if let id = selectedDeviceID, !devices.contains(where: { $0.id == id }) {
                selectedDeviceID = nil
            }
            if ProcessInfo.processInfo.environment["RETILIUM_OPEN_FIRST_BLE"] == "1",
               selectedDeviceID == nil,
               let first = devices.first {
                selectedDeviceID = first.id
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
        selectedDeviceID = nil
    }

    // MARK: Hero

    private var scanningHero: some View {
        let namedCount = bluetooth.devices.filter { !$0.isUnnamed }.count
        let connectableCount = bluetooth.devices.filter(\.isConnectable).count
        let manufacturerCount = bluetooth.devices.filter { $0.manufacturerID != nil }.count
        let strongest = bluetooth.devices.first

        return HeroCard(padding: 22) {
            VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        LiveWaveIndicator(tint: hero.accent)
                        Text(bluetooth.isScanning ? L("实时监听中", "Listening Live") : L("已暂停监听", "Listening Paused"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(hero.accent)
                        Spacer(minLength: 8)
                        if let started = bluetooth.scanStartedAt, bluetooth.isScanning {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(L("已监听 \(formatElapsed(context.date.timeIntervalSince(started)))", "Listening \(formatElapsed(context.date.timeIntervalSince(started)))"))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(hero.tertiaryText)
                            }
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "\(bluetooth.devices.count)")
                            .font(.display(36, .bold))
                            .monospacedDigit()
                            .foregroundStyle(hero.primaryText)
                        Text(L("台 BLE 设备", "BLE devices"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(hero.secondaryText)
                    }

                    if let strongest {
                        HStack(spacing: 7) {
                            SignalBarsView(rssi: strongest.rssi, bluetooth: true, tint: hero.accent)
                            Text(L("最强信号：\(strongest.displayName) · \(strongest.rssi) dBm", "Strongest: \(strongest.displayName) · \(strongest.rssi) dBm"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(hero.primaryText.opacity(0.9))
                                .lineLimit(1)
                        }
                    } else {
                        Text(L("正在等待附近设备发出广播…", "Waiting for nearby devices to advertise…"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(hero.secondaryText)
                    }

                    HStack(spacing: 7) {
                        TagView(text: L("有名称 \(namedCount)", "Named \(namedCount)"), color: hero.tagColor, icon: "tag.fill")
                        TagView(text: L("可连接 \(connectableCount)", "Connectable \(connectableCount)"), color: hero.tagColor, icon: "link")
                        TagView(text: L("含厂商数据 \(manufacturerCount)", "With Vendor Data \(manufacturerCount)"), color: hero.tagColor, icon: "building.2.fill")
                        if bluetooth.totalAdvertisements > 0 {
                            Text(L("累计 \(bluetooth.totalAdvertisements) 次广播", "\(bluetooth.totalAdvertisements) advertisements"))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(hero.faintText)
                                .lineLimit(1)
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var statusHero: some View {
        let availability = bluetooth.availability
        return HeroCard(padding: 22) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(hero.insetFill).frame(width: 90, height: 90)
                    if availability == .unknown || availability == .resetting {
                        ProgressView().controlSize(.regular).tint(hero.accent)
                    } else {
                        Image(systemName: availability.symbolName)
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(hero.secondaryText)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(availability.title)
                        .font(.display(23, .bold))
                        .foregroundStyle(hero.primaryText)
                    Text(availability.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(hero.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 9) {
                        switch availability {
                        case .poweredOff:
                            Button {
                                openBluetoothSettings()
                            } label: {
                                Label(L("打开蓝牙设置", "Open Bluetooth Settings"), systemImage: "gearshape")
                            }
                            .buttonStyle(HeroButtonStyle())
                        case .unauthorized:
                            Button {
                                openBluetoothPrivacySettings()
                            } label: {
                                Label(L("打开蓝牙隐私设置", "Open Bluetooth Privacy Settings"), systemImage: "lock.shield")
                            }
                            .buttonStyle(HeroButtonStyle())
                        case .unknown, .resetting:
                            Text(L("系统蓝牙服务就绪后会自动开始扫描", "Scanning starts automatically once the Bluetooth service is ready"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(hero.faintText)
                        default:
                            EmptyView()
                        }
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Devices

    private var devicesHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(L("附近设备", "Nearby Devices")).font(.display(18, .bold))
                        Text(filter.isActive ? "\(filteredDevices.count) / \(bluetooth.devices.count)" : "\(filteredDevices.count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.violet)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.violet.opacity(0.13)))
                    }
                    Text(L("按信号强度从强到弱排序 · 广播密集时列表约每 0.5 秒刷新一次", "Sorted by signal strength · updates roughly every 0.5 s in busy radio environments"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    bluetooth.clear()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(PlainIconButtonStyle(tint: .secondary, size: 28))
                .disabled(bluetooth.devices.isEmpty)
                .help(L("清空设备列表（保留自定义名称）", "Clear device list (custom names are kept)"))
            }
            HStack(spacing: 12) {
                Toggle(L("隐藏未命名", "Hide Unnamed"), isOn: $filter.hideUnnamed)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                Toggle(L("仅可连接", "Connectable Only"), isOn: $filter.onlyConnectable)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                if !vendorOptions.isEmpty {
                    Picker(L("厂商", "Vendor"), selection: $filter.vendor) {
                        Text(L("全部厂商", "All Vendors")).tag("")
                        ForEach(vendorOptions, id: \.self) { vendor in
                            Text(vendor).tag(vendor)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 150)
                    .help(L("按厂商筛选", "Filter by vendor"))
                }
                if !serviceOptions.isEmpty {
                    Picker(L("服务", "Service"), selection: $filter.serviceUUID) {
                        Text(L("全部服务", "All Services")).tag("")
                        ForEach(serviceOptions, id: \.self) { uuid in
                            Text(BluetoothCatalog.serviceName(uuid: uuid)).tag(uuid)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 180)
                    .help(L("按广播服务筛选", "Filter by advertised service"))
                }
                if filter.isActive {
                    Button {
                        filter = BLEDeviceFilter()
                    } label: {
                        Label(L("清除筛选", "Clear Filters"), systemImage: "xmark.circle")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.violet)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var devicesContent: some View {
            if bluetooth.devices.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "dot.radiowaves.left.and.right",
                        title: bluetooth.availability == .poweredOn ? L("正在监听 BLE 广播…", "Listening for BLE Advertisements…") : L("尚未发现设备", "No Devices Found Yet"),
                        message: bluetooth.availability == .poweredOn
                            ? L("让附近的蓝牙设备保持在广播状态即可自动出现。部分设备（如旧款经典蓝牙耳机）只使用经典蓝牙，不会出现在 BLE 列表中；BLE 设备的广播间隔也可能长达数秒。", "Keep nearby BLE devices advertising and they will appear automatically. Some devices (such as older classic Bluetooth headphones) only use Classic Bluetooth and will not show up here; BLE advertising intervals can also be several seconds long.")
                            : L("蓝牙就绪并开始扫描后，附近的低功耗蓝牙设备会实时出现在这里。", "Once Bluetooth is ready and scanning starts, nearby BLE devices will appear here in real time."),
                        actionTitle: bluetooth.availability.canScan && !bluetooth.wantsScanning ? L("开始扫描", "Start Scanning") : nil,
                        action: bluetooth.availability.canScan && !bluetooth.wantsScanning ? { bluetooth.startScanning() } : nil
                    )
                }
            } else if filteredDevices.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "line.3.horizontal.decrease",
                        title: L("筛选后没有设备", "No Devices Match the Filters"),
                        message: L("当前筛选条件（未命名、可连接、厂商或服务）过滤了所有设备。", "All devices are currently filtered out by the unnamed, connectable, vendor or service filters."),
                        actionTitle: L("清除筛选", "Clear Filters"),
                        action: {
                            filter = BLEDeviceFilter()
                        }
                    )
                }
            } else if viewModeBinding.wrappedValue == .list {
                LazyVStack(spacing: 8) {
                    ForEach(filteredDevices) { device in
                        BLEDeviceListRow(device: device, isSelected: selectedDeviceID == device.id) {
                            selectedDeviceID = device.id
                        }
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 310, maximum: 520), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredDevices) { device in
                        BLEDeviceCard(device: device, isSelected: selectedDeviceID == device.id) {
                            selectedDeviceID = device.id
                        }
                    }
                }
            }
    }

    private var infoNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.violet)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("关于蓝牙信号强度", "About Bluetooth Signal Strength"))
                    .font(.system(size: 12, weight: .semibold))
                Text(L("RSSI（接收信号强度指示）以 dBm 为单位，数值越接近 0 表示信号越强。它受发射功率、墙体与人体遮挡、设备朝向影响显著，因此“估算距离”仅在广播包含 TX Power 时给出粗略参考。macOS 的公开框架只暴露低功耗蓝牙（BLE）广播，经典蓝牙设备的信号强度无法读取。", "RSSI (Received Signal Strength Indicator) is measured in dBm; values closer to 0 mean a stronger signal. It is heavily affected by transmit power, walls, body blockage and device orientation, so the estimated distance is only a rough guide and only appears when the advertisement includes TX Power. macOS public frameworks expose Bluetooth Low Energy (BLE) advertisements only; classic Bluetooth signal strength cannot be read."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.violet.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.violet.opacity(0.13), lineWidth: 1))
    }

    private func formatElapsed(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - BLE device list row

private struct BLEDeviceListRow: View {
    let device: BLEDevice
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: device.rssi) }

    var body: some View {
        Button(action: onSelect) {
            GlassCard(padding: 12, radius: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Theme.violet.opacity(0.12))
                            .frame(width: 36, height: 36)
                        Image(systemName: device.symbolName)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.violet)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(device.displayName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(device.isUnnamed ? Color.secondary : Color.primary)
                                .lineLimit(1)
                            if device.isConnectable {
                                Image(systemName: "link")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 17, height: 17)
                                    .background(Circle().fill(Theme.accent.opacity(0.13)))
                                    .help(L("可连接（Connectable）", "Connectable"))
                            }
                        }
                        HStack(spacing: 5) {
                            Text(device.companyLabel)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text("· \(device.shortIdentifier)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if let distance = device.estimatedDistanceMeters {
                                Text(distance > 20 ? "> 20 m" : L(String(format: "约 %.1f m", distance), String(format: "~%.1f m", distance)))
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if device.serviceNames.isEmpty {
                            Text(L("无广播服务 UUID", "No Service UUIDs Advertised"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            HStack(spacing: 4) {
                                ForEach(Array(device.serviceNames.prefix(2).enumerated()), id: \.offset) { _, name in
                                    Text(name)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.violet)
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Theme.violet.opacity(0.11)))
                                }
                                if device.serviceNames.count > 2 {
                                    Text("+\(device.serviceNames.count - 2)")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(device.rssi)")
                                .font(.display(16, .bold))
                                .monospacedDigit()
                                .foregroundStyle(color)
                            Text("dBm")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 5) {
                            SignalBarsView(rssi: device.rssi, bluetooth: true)
                            Text(SignalQuality.label(forRSSI: device.rssi))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(color)
                        }
                    }
                    .frame(width: 112, alignment: .trailing)
                }
                .frame(minHeight: 52)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Theme.violet.opacity(0.85) : Theme.violet.opacity(hovering ? 0.32 : 0),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(device.manufacturerDataHex.isEmpty ? L("未广播厂商自定义数据", "No manufacturer-specific data advertised") : L("厂商数据：\(device.manufacturerDataHex)", "Manufacturer data: \(device.manufacturerDataHex)"))
    }
}

// MARK: - BLE device card

private struct BLEDeviceCard: View {
    let device: BLEDevice
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: device.rssi) }
    private var score: Double { min(max(SignalQuality.score(forRSSI: device.rssi), 0.03), 1) }

    var body: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Theme.violet.opacity(0.12))
                            .frame(width: 38, height: 38)
                        Image(systemName: device.symbolName)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Theme.violet)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(device.displayName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(device.isUnnamed ? Color.secondary : Color.primary)
                                .lineLimit(1)
                            if device.isConnectable {
                                Image(systemName: "link")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 19, height: 19)
                                    .background(Circle().fill(Theme.accent.opacity(0.13)))
                                    .help(L("可连接（Connectable）", "Connectable"))
                            }
                        }
                        Text("\(device.companyLabel) · \(device.shortIdentifier)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(device.rssi)")
                                .font(.display(20, .bold))
                                .monospacedDigit()
                                .foregroundStyle(color)
                            Text("dBm")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 5) {
                            SignalBarsView(rssi: device.rssi, bluetooth: true)
                            Text(SignalQuality.label(forRSSI: device.rssi))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(color)
                        }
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
                    if device.serviceNames.isEmpty {
                        Text(L("无广播服务 UUID", "No Service UUIDs Advertised"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        ForEach(Array(device.serviceNames.prefix(2).enumerated()), id: \.offset) { index, name in
                            Text(name)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Theme.violet)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Theme.violet.opacity(0.11)))
                                .help(device.serviceUUIDs.indices.contains(index) ? L("服务 UUID：\(device.serviceUUIDs[index])", "Service UUID: \(device.serviceUUIDs[index])") : name)
                        }
                        if device.serviceNames.count > 2 {
                            Text("+\(device.serviceNames.count - 2)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let distance = device.estimatedDistanceMeters {
                        Text(distance > 20 ? "> 20 m" : L(String(format: "约 %.1f m", distance), String(format: "~%.1f m", distance)))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.primary.opacity(0.055)))
                            .help(L("根据广播中的 TX Power 与当前 RSSI 进行对数路径损耗估算，实际距离受遮挡影响很大", "Log-distance path loss estimate based on advertised TX Power and current RSSI; actual distance varies greatly with obstacles"))
                    }
                    Spacer(minLength: 4)
                    Text(TimestampFormatter.relative(device.lastSeen, now: Date()))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Theme.violet.opacity(0.85) : Theme.violet.opacity(hovering ? 0.32 : 0),
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering = $0 }
        .onTapGesture(perform: onSelect)
        .hoverScale(hovering, amount: 1.008)
        .help(device.manufacturerDataHex.isEmpty ? L("未广播厂商自定义数据", "No manufacturer-specific data advertised") : L("厂商数据：\(device.manufacturerDataHex)", "Manufacturer data: \(device.manufacturerDataHex)"))
    }
}
