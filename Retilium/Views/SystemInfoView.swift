import SwiftUI

struct SystemInfoView: View {
    @Environment(SystemInfoViewModel.self) private var system

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "系统信息",
                    subtitle: "Apple Silicon 硬件、macOS 软件版本与本机网络接口详情。",
                    symbol: AppSection.system.symbol
                ) {
                    HStack(spacing: 9) {
                        Button {
                            NotificationCenter.default.post(name: .requestReportPreview, object: nil)
                        } label: {
                            Label("快速查看报告", systemImage: "doc.text.magnifyingglass")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("使用 Quick Look 预览完整网络诊断报告（⇧⌘P）")

                        Button {
                            Task { await system.reload() }
                        } label: {
                            if system.isLoading {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("刷新中…")
                                }
                            } else {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(system.isLoading)
                        .keyboardShortcut("r", modifiers: [.command])
                    }
                }

                if let snapshot = system.snapshot {
                    hardwareHero(snapshot)
                    detailColumns(snapshot)
                    networkCard(snapshot.network)
                } else {
                    loadingState
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: 1320, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .task {
            await system.loadIfNeeded()
        }
    }

    // MARK: Loading

    private var loadingState: some View {
        VStack(spacing: 16) {
            HeroCard(padding: 24) {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("正在读取 Apple Silicon 硬件与 macOS 信息…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.8))
                    Spacer()
                }
                .frame(height: 70)
            }
            HStack(spacing: 16) {
                LoadingPlaceholder(height: 280)
                LoadingPlaceholder(height: 280)
            }
            LoadingPlaceholder(height: 200)
        }
    }

    // MARK: Hardware hero

    private func hardwareHero(_ snapshot: SystemSnapshot) -> some View {
        let hw = snapshot.hardware
        let usedFraction = hw.storageUsedFraction
        return HeroCard(padding: 24) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 66, height: 66)
                        Image(systemName: "cpu")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(Theme.accentBright)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            StatusDot(color: Theme.accentBright, pulsing: true)
                            Text("APPLE SILICON")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(1.3)
                                .foregroundStyle(Theme.accentBright)
                        }
                        Text("\(hw.chip) · \(hw.modelName)")
                            .font(.rounded(28, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("型号标识 \(hw.modelIdentifier) · \(hw.architecture) · \(snapshot.software.osName) \(snapshot.software.osVersion)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.6))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 0) {
                        heroSpec(label: "CPU", value: "\(hw.totalCores)", unit: "核", detail: "\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效")
                        heroSpecDivider
                        heroSpec(label: "GPU", value: hw.gpuCores.map { "\($0)" } ?? "—", unit: "核", detail: "Metal 图形")
                        heroSpecDivider
                        heroSpec(label: "内存", value: ByteFormatter.memory(hw.memoryBytes), unit: "", detail: "统一内存")
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive").font(.system(size: 10.5, weight: .semibold))
                            Text("内置存储").font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.white.opacity(0.62))
                        Spacer()
                        Text("已用 \(ByteFormatter.storage(hw.storageUsedBytes)) / 共 \(ByteFormatter.storage(hw.storageTotalBytes)) · 可用 \(ByteFormatter.storage(hw.storageFreeBytes))")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.58))
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.13))
                            Capsule()
                                .fill(LinearGradient(colors: [Theme.accentBright, Theme.blue], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(10, proxy.size.width * usedFraction))
                        }
                    }
                    .frame(height: 7)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
            }
        }
    }

    private func heroSpec(label: String, value: String, unit: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.5))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.rounded(23, .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.6))
                }
            }
            Text(detail)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.48))
                .lineLimit(1)
        }
        .frame(minWidth: 58, alignment: .leading)
    }

    private var heroSpecDivider: some View {
        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 36).padding(.horizontal, 12)
    }

    // MARK: Detail cards

    private func detailColumns(_ snapshot: SystemSnapshot) -> some View {
        let hw = snapshot.hardware
        let sw = snapshot.software
        return HStack(alignment: .top, spacing: 16) {
            GlassCard(padding: 18, radius: 19) {
                VStack(alignment: .leading, spacing: 13) {
                    cardHeader(symbol: "cpu", tint: Theme.accent, title: "硬件详情", subtitle: "Apple Silicon 片上系统")
                    VStack(spacing: 9) {
                        detailRow("机型名称", hw.modelName)
                        detailRow("型号标识", hw.modelIdentifier, mono: true)
                        detailRow("芯片", hw.chip)
                        detailRow("架构", hw.architecture, mono: true)
                        detailRow("CPU 核心", "\(hw.totalCores) 核（\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效）")
                        detailRow("GPU 核心", hw.gpuCores.map { "\($0) 核" } ?? "—")
                        detailRow("统一内存", ByteFormatter.memory(hw.memoryBytes), mono: true)
                        detailRow("内置存储", "\(ByteFormatter.storage(hw.storageUsedBytes)) 已用 / \(ByteFormatter.storage(hw.storageTotalBytes)) 总计")
                        if let bootROM = hw.bootROMVersion {
                            detailRow("启动固件", bootROM, mono: true)
                        }
                        if let loader = hw.osLoaderVersion {
                            detailRow("系统加载器", loader, mono: true)
                        }
                        if !hw.displays.isEmpty {
                            Divider().opacity(0.5).padding(.vertical, 2)
                            ForEach(hw.displays) { display in
                                detailRow(display.isMain ? "主显示器" : "显示器", "\(display.name) · \(display.resolution)")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassCard(padding: 18, radius: 19) {
                VStack(alignment: .leading, spacing: 13) {
                    cardHeader(symbol: "gearshape", tint: Theme.blue, title: "软件详情", subtitle: "macOS 与运行环境")
                    VStack(spacing: 9) {
                        detailRow("操作系统", "\(sw.osName) \(sw.osVersion)")
                        detailRow("构建版本", sw.osBuild, mono: true)
                        detailRow("内核版本", sw.kernelVersion, mono: true)
                        detailRow("运行时间", DurationFormatter.uptime(sw.uptime))
                        detailRow("计算机名", sw.computerName)
                        detailRow("主机名", sw.hostName, mono: true)
                        detailRow("用户名", sw.userName)
                        detailRow("默认 Shell", sw.shell, mono: true)
                        detailRow("区域设置", sw.localeIdentifier, mono: true)
                        detailRow("时区", sw.timeZoneIdentifier, mono: true)
                        detailRow("Retilium", "版本 \(sw.appVersion)", mono: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func cardHeader(symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            IconBubble(symbol: symbol, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14.5, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func detailRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(mono ? .system(size: 12, weight: .medium, design: .monospaced) : .system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Network interfaces

    private func networkCard(_ network: NetworkSnapshot) -> some View {
        GlassCard(padding: 18, radius: 19) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    cardHeader(symbol: "network", tint: Theme.violet, title: "网络接口", subtitle: "接口、地址、网关与 DNS")
                    Spacer()
                    Text("\(network.activeInterfaces.count) 个活动接口")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.055)))
                }

                FlowLayout(spacing: 7) {
                    TagView(text: "主机名 \(network.hostName)", color: Theme.accent, icon: "desktopcomputer")
                    TagView(text: "默认网关 \(network.defaultGateway ?? "—")", color: Theme.amber, icon: "arrow.triangle.branch")
                    if network.dnsServers.isEmpty {
                        TagView(text: "DNS —", color: Theme.blue, icon: "globe")
                    } else {
                        ForEach(network.dnsServers, id: \.self) { server in
                            TagView(text: "DNS \(server)", color: Theme.blue, icon: "globe")
                        }
                    }
                    ForEach(network.searchDomains, id: \.self) { domain in
                        TagView(text: "搜索域 \(domain)", color: Theme.violet, icon: "magnifyingglass")
                    }
                }

                Divider().opacity(0.5)

                if network.interfaces.isEmpty {
                    Text("未检测到可显示的网络接口。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        ForEach(network.interfaces) { iface in
                            interfaceRow(iface, isPrimary: iface.id == network.primaryInterface?.id)
                        }
                    }
                }
            }
        }
    }

    private func interfaceRow(_ iface: NetworkInterfaceInfo, isPrimary: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            IconBubble(symbol: interfaceSymbol(iface), tint: isPrimary ? Theme.accent : Theme.blue, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(iface.kindLabel)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(iface.name)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
                    if isPrimary {
                        TagView(text: "主接口", color: Theme.accent)
                    }
                }
                HStack(spacing: 5) {
                    Circle().fill(iface.isRunning ? Theme.green : Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                    Text(iface.isRunning ? "已连接" : "未连接")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    if let mac = iface.macAddress {
                        Text("· \(mac)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(width: 196, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("IPv4").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                if iface.ipv4.isEmpty {
                    Text("—").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                } else {
                    ForEach(iface.ipv4) { net in
                        Text(net.cidr)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.accent)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(width: 150, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("IPv6").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                if iface.ipv6.isEmpty {
                    Text("—").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                } else {
                    Text(iface.ipv6.prefix(2).joined(separator: "\n"))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                Text("MAC").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                Text(iface.macAddress ?? "—")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(width: 136, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(isPrimary ? Theme.accent.opacity(0.055) : Color.primary.opacity(0.028))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isPrimary ? Theme.accent.opacity(0.18) : Color.primary.opacity(0.05), lineWidth: 1)
        }
    }

    private func interfaceSymbol(_ iface: NetworkInterfaceInfo) -> String {
        let kind = iface.kindLabel.lowercased()
        if kind.contains("wi-fi") || kind.contains("wifi") || kind.contains("无线") { return "wifi" }
        if kind.contains("ethernet") || kind.contains("以太") { return "cable.connector" }
        if iface.name.hasPrefix("bridge") { return "network" }
        if iface.name.hasPrefix("utun") || iface.name.hasPrefix("ipsec") || iface.name.hasPrefix("ppp") { return "lock.shield" }
        return "network"
    }
}
