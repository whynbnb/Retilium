import SwiftUI

struct SystemInfoView: View {
    @Environment(SystemInfoViewModel.self) private var system
    @Environment(\.colorScheme) private var colorScheme

    private var hero: HeroPalette { HeroPalette(isDark: colorScheme == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: L("系统信息", "System Info"),
                subtitle: L("Apple Silicon 硬件、macOS 软件版本与本机网络接口详情。", "Apple Silicon hardware, macOS version and local network interface details."),
                symbol: AppSection.system.symbol
            ) {
                HStack(spacing: 9) {
                    Button {
                        NotificationCenter.default.post(name: .requestReportPreview, object: nil)
                    } label: {
                        Label(L("快速查看报告", "Quick Look Report"), systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .help(L("使用 Quick Look 预览完整网络诊断报告（⇧⌘P）", "Preview the full network diagnostics report with Quick Look (⇧⌘P)"))

                    Button {
                        Task { await system.reload() }
                    } label: {
                        if system.isLoading {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(L("刷新中…", "Refreshing…"))
                            }
                        } else {
                            Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(system.isLoading)
                    .keyboardShortcut("r", modifiers: [.command])
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    if let snapshot = system.snapshot {
                        hardwareHero(snapshot)
                        detailColumns(snapshot)
                        networkCard(snapshot.network)
                    } else {
                        loadingState
                    }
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
        }
    }

    // MARK: Loading

    private var loadingState: some View {
        VStack(spacing: 16) {
            HeroCard(padding: 24) {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small).tint(hero.accent)
                    Text(L("正在读取 Apple Silicon 硬件与 macOS 信息…", "Reading Apple Silicon hardware and macOS information…"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(hero.secondaryText)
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
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(hero.insetFill)
                            .frame(width: 66, height: 66)
                        Image(systemName: "cpu")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(hero.accent)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            StatusDot(color: hero.accent, pulsing: true)
                            Text("APPLE SILICON")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(1.3)
                                .foregroundStyle(hero.accent)
                        }
                        Text("\(hw.chip) · \(hw.modelName)")
                            .font(.display(28, .bold))
                            .foregroundStyle(hero.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(L("型号标识 \(hw.modelIdentifier) · \(hw.architecture) · \(snapshot.software.osName) \(snapshot.software.osVersion)", "Model \(hw.modelIdentifier) · \(hw.architecture) · \(snapshot.software.osName) \(snapshot.software.osVersion)"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(hero.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 0) {
                        heroSpec(label: "CPU", value: "\(hw.totalCores)", unit: L("核", "cores"), detail: L("\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效", "\(hw.performanceCores)P + \(hw.efficiencyCores)E"))
                        heroSpecDivider
                        heroSpec(label: "GPU", value: hw.gpuCores.map { "\($0)" } ?? "—", unit: L("核", "cores"), detail: L("Metal 图形", "Metal GPU"))
                        heroSpecDivider
                        heroSpec(label: L("内存", "Memory"), value: ByteFormatter.memory(hw.memoryBytes), unit: "", detail: L("统一内存", "Unified Memory"))
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive").font(.system(size: 10.5, weight: .semibold))
                            Text(L("内置存储", "Internal Storage")).font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(hero.secondaryText)
                        Spacer()
                        Text(L("已用 \(ByteFormatter.storage(hw.storageUsedBytes)) / 共 \(ByteFormatter.storage(hw.storageTotalBytes)) · 可用 \(ByteFormatter.storage(hw.storageFreeBytes))", "\(ByteFormatter.storage(hw.storageUsedBytes)) used of \(ByteFormatter.storage(hw.storageTotalBytes)) · \(ByteFormatter.storage(hw.storageFreeBytes)) free"))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(hero.secondaryText)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(hero.track)
                            Capsule()
                                .fill(hero.accent)
                                .frame(width: max(10, proxy.size.width * usedFraction))
                        }
                    }
                    .frame(height: 7)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hero.softFill))
            }
        }
    }

    private func heroSpec(label: String, value: String, unit: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hero.tertiaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.display(23, .bold))
                    .monospacedDigit()
                    .foregroundStyle(hero.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit).font(.system(size: 10.5, weight: .medium)).foregroundStyle(hero.secondaryText)
                }
            }
            Text(detail)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(hero.faintText)
                .lineLimit(1)
        }
        .frame(minWidth: 58, alignment: .leading)
    }

    private var heroSpecDivider: some View {
        Rectangle().fill(hero.divider).frame(width: 1, height: 36).padding(.horizontal, 12)
    }

    // MARK: Detail cards

    private func detailColumns(_ snapshot: SystemSnapshot) -> some View {
        let hw = snapshot.hardware
        let sw = snapshot.software
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 16) {
            GlassCard(padding: 18, radius: 12) {
                VStack(alignment: .leading, spacing: 13) {
                    cardHeader(symbol: "cpu", tint: Theme.accent, title: L("硬件详情", "Hardware"), subtitle: L("Apple Silicon 片上系统", "Apple Silicon system on a chip"))
                    VStack(spacing: 9) {
                        detailRow(L("机型名称", "Model Name"), hw.modelName)
                        detailRow(L("型号标识", "Model ID"), hw.modelIdentifier, mono: true)
                        detailRow(L("芯片", "Chip"), hw.chip)
                        detailRow(L("架构", "Architecture"), hw.architecture, mono: true)
                        detailRow(L("CPU 核心", "CPU Cores"), L("\(hw.totalCores) 核（\(hw.performanceCores) 性能 + \(hw.efficiencyCores) 能效）", "\(hw.totalCores) cores (\(hw.performanceCores) performance + \(hw.efficiencyCores) efficiency)"))
                        detailRow(L("GPU 核心", "GPU Cores"), hw.gpuCores.map { L("\($0) 核", "\($0) cores") } ?? "—")
                        detailRow(L("统一内存", "Unified Memory"), ByteFormatter.memory(hw.memoryBytes), mono: true)
                        detailRow(L("内置存储", "Internal Storage"), L("\(ByteFormatter.storage(hw.storageUsedBytes)) 已用 / \(ByteFormatter.storage(hw.storageTotalBytes)) 总计", "\(ByteFormatter.storage(hw.storageUsedBytes)) used / \(ByteFormatter.storage(hw.storageTotalBytes)) total"))
                        if let bootROM = hw.bootROMVersion {
                            detailRow(L("启动固件", "Boot ROM"), bootROM, mono: true)
                        }
                        if let loader = hw.osLoaderVersion {
                            detailRow(L("系统加载器", "OS Loader"), loader, mono: true)
                        }
                        if !hw.displays.isEmpty {
                            Divider().opacity(0.5).padding(.vertical, 2)
                            ForEach(hw.displays) { display in
                                detailRow(display.isMain ? L("主显示器", "Main Display") : L("显示器", "Display"), "\(display.name) · \(display.resolution)")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            GlassCard(padding: 18, radius: 12) {
                VStack(alignment: .leading, spacing: 13) {
                    cardHeader(symbol: "gearshape", tint: Theme.blue, title: L("软件详情", "Software"), subtitle: L("macOS 与运行环境", "macOS and runtime environment"))
                    VStack(spacing: 9) {
                        detailRow(L("操作系统", "Operating System"), "\(sw.osName) \(sw.osVersion)")
                        detailRow(L("构建版本", "Build"), sw.osBuild, mono: true)
                        detailRow(L("内核版本", "Kernel"), sw.kernelVersion, mono: true)
                        detailRow(L("运行时间", "Uptime"), DurationFormatter.uptime(sw.uptime))
                        detailRow(L("计算机名", "Computer Name"), sw.computerName)
                        detailRow(L("主机名", "Host Name"), sw.hostName, mono: true)
                        detailRow(L("用户名", "User Name"), sw.userName)
                        detailRow(L("默认 Shell", "Default Shell"), sw.shell, mono: true)
                        detailRow(L("区域设置", "Locale"), sw.localeIdentifier, mono: true)
                        detailRow(L("时区", "Time Zone"), sw.timeZoneIdentifier, mono: true)
                        detailRow("Retilium", L("版本 \(sw.appVersion)", "Version \(sw.appVersion)"), mono: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        GlassCard(padding: 18, radius: 12) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    cardHeader(symbol: "network", tint: Theme.violet, title: L("网络接口", "Network Interfaces"), subtitle: L("接口、地址、网关与 DNS", "Interfaces, addresses, gateway and DNS"))
                    Spacer()
                    Text(L("\(network.activeInterfaces.count) 个活动接口", "\(network.activeInterfaces.count) active interfaces"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.055)))
                }

                FlowLayout(spacing: 7) {
                    TagView(text: L("主机名 \(network.hostName)", "Host \(network.hostName)"), color: Theme.accent, icon: "desktopcomputer")
                    TagView(text: L("默认网关 \(network.defaultGateway ?? "—")", "Gateway \(network.defaultGateway ?? "—")"), color: Theme.amber, icon: "arrow.triangle.branch")
                    if network.dnsServers.isEmpty {
                        TagView(text: "DNS —", color: Theme.blue, icon: "globe")
                    } else {
                        ForEach(network.dnsServers, id: \.self) { server in
                            TagView(text: "DNS \(server)", color: Theme.blue, icon: "globe")
                        }
                    }
                    ForEach(network.searchDomains, id: \.self) { domain in
                        TagView(text: L("搜索域 \(domain)", "Search Domain \(domain)"), color: Theme.violet, icon: "magnifyingglass")
                    }
                }

                Divider().opacity(0.5)

                if network.interfaces.isEmpty {
                    Text(L("未检测到可显示的网络接口。", "No displayable network interfaces were detected."))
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
                        TagView(text: L("主接口", "Primary"), color: Theme.accent)
                    }
                }
                HStack(spacing: 5) {
                    Circle().fill(iface.isRunning ? Theme.green : Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                    Text(iface.isRunning ? L("已连接", "Connected") : L("未连接", "Disconnected"))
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
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isPrimary ? Theme.accent.opacity(0.055) : Color.primary.opacity(0.028))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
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
