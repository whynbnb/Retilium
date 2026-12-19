import SwiftUI

struct BluetoothView: View {
    @Environment(BluetoothScanner.self) private var bluetooth
    @State private var hideUnnamed = false
    @State private var onlyConnectable = false

    private var filteredDevices: [BLEDevice] {
        bluetooth.devices.filter { device in
            if hideUnnamed, device.isUnnamed { return false }
            if onlyConnectable, !device.isConnectable { return false }
            return true
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "蓝牙扫描",
                    subtitle: "实时监听附近低功耗蓝牙（BLE）设备的广播数据包、厂商信息与信号强度（RSSI）。",
                    symbol: AppSection.bluetooth.symbol
                ) {
                    HStack(spacing: 9) {
                        Button {
                            bluetooth.restart()
                        } label: {
                            Label("重新开始", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!bluetooth.availability.canScan)
                        .help("清空当前列表并重新开始监听")

                        Button {
                            if bluetooth.isScanning || bluetooth.wantsScanning {
                                bluetooth.stopScanning()
                            } else {
                                bluetooth.startScanning()
                            }
                        } label: {
                            Label(bluetooth.isScanning ? "停止扫描" : "开始扫描", systemImage: bluetooth.isScanning ? "stop.fill" : "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: bluetooth.isScanning ? Theme.rose : Theme.violet))
                    }
                }

                if bluetooth.availability == .poweredOn {
                    scanningHero
                } else {
                    statusHero
                }

                devicesSection

                infoNote
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: 1320, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .task {
            bluetooth.startScanning()
        }
        .onDisappear {
            bluetooth.stopScanning()
        }
    }

    // MARK: Hero

    private var scanningHero: some View {
        let namedCount = bluetooth.devices.filter { !$0.isUnnamed }.count
        let connectableCount = bluetooth.devices.filter(\.isConnectable).count
        let manufacturerCount = bluetooth.devices.filter { $0.manufacturerID != nil }.count
        let strongest = bluetooth.devices.first

        return HeroCard(gradient: Theme.bleGradient, padding: 24) {
            HStack(spacing: 22) {
                RadarSweepView(tint: Color(red: 0.72, green: 0.70, blue: 1.0), period: 2.3)
                    .frame(width: 160, height: 160)
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        LiveWaveIndicator(tint: Theme.accentBright)
                        Text(bluetooth.isScanning ? "实时监听中" : "已暂停监听")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accentBright)
                        Spacer(minLength: 8)
                        if let started = bluetooth.scanStartedAt, bluetooth.isScanning {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text("已监听 \(formatElapsed(context.date.timeIntervalSince(started)))")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color.white.opacity(0.55))
                            }
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(bluetooth.devices.count)")
                            .font(.rounded(38, .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text("台 BLE 设备")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.68))
                    }

                    if let strongest {
                        HStack(spacing: 7) {
                            SignalBarsView(rssi: strongest.rssi, bluetooth: true, tint: Theme.accentBright)
                            Text("最强信号：\(strongest.displayName) · \(strongest.rssi) dBm")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineLimit(1)
                        }
                    } else {
                        Text("正在等待附近设备发出广播…")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.68))
                    }

                    HStack(spacing: 7) {
                        TagView(text: "有名称 \(namedCount)", color: .white, icon: "tag.fill")
                        TagView(text: "可连接 \(connectableCount)", color: .white, icon: "link")
                        TagView(text: "含厂商数据 \(manufacturerCount)", color: .white, icon: "building.2.fill")
                        if bluetooth.totalAdvertisements > 0 {
                            Text("累计 \(bluetooth.totalAdvertisements) 次广播")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.48))
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var statusHero: some View {
        let availability = bluetooth.availability
        return HeroCard(gradient: Theme.bleGradient, padding: 24) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.08)).frame(width: 90, height: 90)
                    if availability == .unknown || availability == .resetting {
                        ProgressView().controlSize(.regular).tint(.white)
                    } else {
                        Image(systemName: availability.symbolName)
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.8))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(availability.title)
                        .font(.rounded(23, .bold))
                        .foregroundStyle(.white)
                    Text(availability.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 9) {
                        switch availability {
                        case .poweredOff:
                            Button {
                                openBluetoothSettings()
                            } label: {
                                Label("打开蓝牙设置", systemImage: "gearshape")
                            }
                            .buttonStyle(HeroButtonStyle())
                        case .unauthorized:
                            Button {
                                openBluetoothPrivacySettings()
                            } label: {
                                Label("打开蓝牙隐私设置", systemImage: "lock.shield")
                            }
                            .buttonStyle(HeroButtonStyle())
                        case .unknown, .resetting:
                            Text("系统蓝牙服务就绪后会自动开始扫描")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.55))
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

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text("附近设备").font(.rounded(18, .bold))
                        Text("\(filteredDevices.count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.violet)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.violet.opacity(0.13)))
                    }
                    Text("按信号强度从强到弱实时排序 · 广播密集时列表约每 0.24 秒刷新一次")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle("隐藏未命名", isOn: $hideUnnamed)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                Toggle("仅可连接", isOn: $onlyConnectable)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                Button {
                    bluetooth.clear()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(PlainIconButtonStyle(tint: .secondary, size: 28))
                .disabled(bluetooth.devices.isEmpty)
                .help("清空设备列表")
            }

            if bluetooth.devices.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "dot.radiowaves.left.and.right",
                        title: bluetooth.availability == .poweredOn ? "正在监听 BLE 广播…" : "尚未发现设备",
                        message: bluetooth.availability == .poweredOn
                            ? "让附近的蓝牙设备保持在广播状态即可自动出现。部分设备（如旧款经典蓝牙耳机）只使用经典蓝牙，不会出现在 BLE 列表中；BLE 设备的广播间隔也可能长达数秒。"
                            : "蓝牙就绪并开始扫描后，附近的低功耗蓝牙设备会实时出现在这里。",
                        actionTitle: bluetooth.availability.canScan && !bluetooth.wantsScanning ? "开始扫描" : nil,
                        action: bluetooth.availability.canScan && !bluetooth.wantsScanning ? { bluetooth.startScanning() } : nil
                    )
                }
            } else if filteredDevices.isEmpty {
                GlassCard {
                    EmptyStateView(
                        symbol: "line.3.horizontal.decrease",
                        title: "筛选后没有设备",
                        message: "当前“隐藏未命名”或“仅可连接”条件过滤了所有设备。",
                        actionTitle: "清除筛选",
                        action: {
                            hideUnnamed = false
                            onlyConnectable = false
                        }
                    )
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 310, maximum: 520), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredDevices) { device in
                        BLEDeviceCard(device: device)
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
                Text("关于蓝牙信号强度")
                    .font(.system(size: 12, weight: .semibold))
                Text("RSSI（接收信号强度指示）以 dBm 为单位，数值越接近 0 表示信号越强。它受发射功率、墙体与人体遮挡、设备朝向影响显著，因此“估算距离”仅在广播包含 TX Power 时给出粗略参考。macOS 的公开框架只暴露低功耗蓝牙（BLE）广播，经典蓝牙设备的信号强度无法读取。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.violet.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.violet.opacity(0.13), lineWidth: 1))
    }

    private func formatElapsed(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - BLE device card

private struct BLEDeviceCard: View {
    let device: BLEDevice
    @State private var hovering = false

    private var color: Color { Theme.signalColor(forRSSI: device.rssi) }
    private var score: Double { min(max(SignalQuality.score(forRSSI: device.rssi), 0.03), 1) }

    private var symbolName: String {
        let name = device.displayName.lowercased()
        if name.contains("airpods") { return "airpods" }
        if name.contains("watch") { return "applewatch" }
        if name.contains("iphone") { return "iphone" }
        if name.contains("ipad") { return "ipad" }
        if name.contains("macbook") || name.contains("mac ") || name.contains("laptop") { return "laptopcomputer" }
        if name.contains("tv") { return "tv" }
        return "dot.radiowaves.left.and.right"
    }

    var body: some View {
        GlassCard(padding: 14, radius: 17) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(LinearGradient(colors: [Theme.violet.opacity(0.20), Theme.blue.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 38, height: 38)
                        Image(systemName: symbolName)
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
                                    .help("可连接（Connectable）")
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
                                .font(.rounded(20, .bold))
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
                            .fill(LinearGradient(colors: [color.opacity(0.5), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(5, proxy.size.width * score))
                    }
                }
                .frame(height: 4)

                HStack(spacing: 5) {
                    if device.serviceNames.isEmpty {
                        Text("无广播服务 UUID")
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
                                .help(device.serviceUUIDs.indices.contains(index) ? "服务 UUID：\(device.serviceUUIDs[index])" : name)
                        }
                        if device.serviceNames.count > 2 {
                            Text("+\(device.serviceNames.count - 2)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let distance = device.estimatedDistanceMeters {
                        Text(distance > 20 ? "> 20 m" : String(format: "约 %.1f m", distance))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.primary.opacity(0.055)))
                            .help("根据广播中的 TX Power 与当前 RSSI 进行对数路径损耗估算，实际距离受遮挡影响很大")
                    }
                    Spacer(minLength: 4)
                    TimelineView(.periodic(from: .now, by: 2)) { context in
                        Text(TimestampFormatter.relative(device.lastSeen, now: context.date))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(Theme.violet.opacity(hovering ? 0.32 : 0), lineWidth: 1)
        }
        .onHover { hovering = $0 }
        .hoverScale(hovering, amount: 1.008)
        .help(device.manufacturerDataHex.isEmpty ? "未广播厂商自定义数据" : "厂商数据：\(device.manufacturerDataHex)")
    }
}
