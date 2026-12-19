import SwiftUI
import AppKit

struct DeviceInspectorView: View {
    @Environment(LANScannerViewModel.self) private var model

    var body: some View {
        InspectorSidebarPanel {
            if let device = model.selectedDevice {
                DeviceInspectorContent(device: device)
                    .id(device.ip)
            } else {
                InspectorEmptyState(
                    symbol: "sidebar.right",
                    title: L("选择一台设备", "Select a Device"),
                    message: L("点击设备卡片，在这里查看详细信息、开放端口与深度扫描。", "Click a device card to inspect its details, open ports and deep port scan here.")
                )
            }
        }
    }
}

private struct DeviceInspectorContent: View {
    let device: DiscoveredDevice
    @Environment(LANScannerViewModel.self) private var model
    @State private var isEditingName = false
    @State private var draftName = ""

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
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                header
                actionsSection
                factsRow
                latencySection
                historySection
                infoSection
                if !device.bonjourServices.isEmpty {
                    bonjourSection
                }
                openPortsSection
                fingerprintsSection
                DevicePortScanSection(device: device)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.automatic)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            IconBubble(symbol: device.kind.symbolName, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                if isEditingName {
                    HStack(spacing: 5) {
                        TextField(L("自定义名称", "Custom name"), text: $draftName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1))
                            .onSubmit { commitNameEdit() }
                        Button {
                            commitNameEdit()
                        } label: {
                            Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold))
                        }
                        .buttonStyle(PlainIconButtonStyle(tint: Theme.accent, size: 26))
                        .help(L("保存名称", "Save name"))
                        if device.customName != nil {
                            Button {
                                model.renameDevice(device.ip, to: "")
                                isEditingName = false
                            } label: {
                                Image(systemName: "arrow.uturn.backward").font(.system(size: 10.5, weight: .bold))
                            }
                            .buttonStyle(PlainIconButtonStyle(size: 26))
                            .help(L("恢复默认名称", "Restore default name"))
                        }
                        Button {
                            isEditingName = false
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10.5, weight: .bold))
                        }
                        .buttonStyle(PlainIconButtonStyle(size: 26))
                        .help(L("取消", "Cancel"))
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(device.displayName)
                            .font(.display(19, .bold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            draftName = device.customName ?? ""
                            isEditingName = true
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L("编辑显示名称", "Edit display name"))
                    }
                }
                HStack(spacing: 6) {
                    Text(device.kind.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    if device.isLocal {
                        TagView(text: L("本机", "This Mac"), color: Theme.accent, icon: "desktopcomputer")
                    }
                    if device.isGateway {
                        TagView(text: L("默认网关", "Default Gateway"), color: Theme.amber, icon: "arrow.triangle.branch")
                    }
                }
                Button {
                    copyToPasteboard(device.ip)
                } label: {
                    HStack(spacing: 5) {
                        Text(device.ip)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Image(systemName: "doc.on.doc").font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .help(L("复制 IP 地址", "Copy IP address"))
            }
            Spacer(minLength: 0)
        }
    }

    private func commitNameEdit() {
        model.renameDevice(device.ip, to: draftName)
        isEditingName = false
    }

    // MARK: Quick actions

    private var actionsSection: some View {
        InspectorCard(title: L("快捷操作", "Quick Actions"), symbol: "bolt.fill", tint: Theme.accent) {
            FlowLayout(spacing: 7) {
                actionChip(title: L("复制 IP", "Copy IP"), symbol: "doc.on.doc") {
                    copyToPasteboard(device.ip)
                    model.notifyAction(L("已复制 IP 地址 \(device.ip)", "Copied IP address \(device.ip)"))
                }
                if let mac = device.macAddress {
                    actionChip(title: L("复制 MAC", "Copy MAC"), symbol: "number") {
                        copyToPasteboard(mac)
                        model.notifyAction(L("已复制 MAC 地址 \(mac)", "Copied MAC address \(mac)"))
                    }
                }
                actionChip(title: L("复制摘要", "Copy Summary"), symbol: "doc.on.clipboard") {
                    copyToPasteboard(DeviceActionLinks.summary(for: device))
                    model.notifyAction(L("已复制设备摘要", "Copied device summary"))
                }
                if let url = DeviceActionLinks.webURL(for: device) {
                    actionChip(title: L("Web 界面", "Web UI"), symbol: "safari") {
                        NSWorkspace.shared.open(url)
                    }
                }
                if let url = DeviceActionLinks.fileShareURL(for: device) {
                    actionChip(title: L("文件共享", "File Sharing"), symbol: "folder") {
                        NSWorkspace.shared.open(url)
                    }
                }
                actionChip(title: L("复制 SSH", "Copy SSH"), symbol: "terminal") {
                    copyToPasteboard(DeviceActionLinks.sshCommand(for: device))
                    model.notifyAction(L("已复制 SSH 命令", "Copied SSH command"))
                }
                if device.macAddress != nil, !device.isLocal {
                    actionChip(title: L("网络唤醒", "Wake on LAN"), symbol: "power", tint: Theme.amber) {
                        Task { await model.wakeOnLAN(device.ip) }
                    }
                }
            }
        }
    }

    private func actionChip(title: String, symbol: String, tint: Color = Theme.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var factsRow: some View {
        HStack(spacing: 0) {
            fact(value: device.latencyMS.map { String(format: "%.1f", $0) } ?? "—", unit: "ms", label: L("延迟", "Latency"), color: .primary)
            factDivider
            fact(value: "\(device.openPorts.count)", unit: L("个", ""), label: L("开放端口", "Open Ports"), color: Theme.accent)
            factDivider
            fact(value: "\(device.bonjourServices.count)", unit: L("项", ""), label: "Bonjour", color: Theme.blue)
            factDivider
            fact(value: "\(device.discoveryMethods.count)", unit: L("种", ""), label: L("发现方式", "Methods"), color: Theme.violet)
        }
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
    }

    private func fact(value: String, unit: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.display(16, .bold)).monospacedDigit().foregroundStyle(color)
                Text(unit).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
            }
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var factDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1, height: 26)
    }

    private var latencySection: some View {
        InspectorCard(
            title: L("探测延迟", "Probe Latency"),
            symbol: "bolt.horizontal",
            tint: Theme.green,
            trailing: device.latencySourceLabel
        ) {
            VStack(spacing: 8) {
                InfoRow(
                    label: "ICMP Echo",
                    value: latencyText(device.icmpLatencyMS),
                    mono: true,
                    valueColor: device.icmpLatencyMS == nil ? .secondary : Theme.green
                )
                InfoRow(
                    label: L("TCP 握手", "TCP Handshake"),
                    value: latencyText(device.tcpLatencyMS),
                    mono: true,
                    valueColor: device.tcpLatencyMS == nil ? .secondary : Theme.accent
                )
                InfoRow(
                    label: L("最佳延迟", "Best Latency"),
                    value: latencyText(device.bestLatencyMS),
                    mono: true,
                    valueColor: device.bestLatencyMS == nil ? .secondary : .primary
                )
                InfoRow(label: L("最近发现", "Last Seen"), value: TimestampFormatter.dateTime(device.lastSeen), mono: true)
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if let record = model.historyRecord(for: device) {
            let addedPorts = model.addedPortsByKey[device.aliasKey] ?? []
            InspectorCard(
                title: L("发现历史", "Discovery History"),
                symbol: "clock.arrow.circlepath",
                tint: Theme.blue,
                trailing: model.isNewDevice(device) ? L("新设备", "New") : (model.isReturningDevice(device) ? L("重新上线", "Returning") : nil)
            ) {
                VStack(spacing: 8) {
                    InfoRow(label: L("首次发现", "First Seen"), value: TimestampFormatter.dateTime(record.firstSeen), mono: true)
                    InfoRow(label: L("最近发现", "Last Seen"), value: TimestampFormatter.dateTime(record.lastSeen), mono: true)
                    InfoRow(label: L("累计发现", "Times Seen"), value: L("\(record.seenCount) 次", "\(record.seenCount)×"), mono: true)
                    InfoRow(
                        label: L("新增端口", "New Ports"),
                        value: addedPorts.isEmpty ? L("无", "None") : addedPorts.sorted().map(String.init).joined(separator: ", "),
                        mono: !addedPorts.isEmpty,
                        valueColor: addedPorts.isEmpty ? .secondary : Theme.green
                    )
                }
            }
        }
    }

    private func latencyText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f ms", value)
    }

    // MARK: Sections

    private var infoSection: some View {
        InspectorCard(title: L("设备信息", "Device Info"), symbol: "info.circle", tint: Theme.accent) {
            VStack(spacing: 8) {
                InfoRow(label: "IP", value: device.ip, mono: true, valueColor: Theme.accent, copyable: true)
                if device.isLocal {
                    InfoRow(label: L("本机接口", "Local Interface"), value: device.localInterfaceLabel ?? "—")
                }
                InfoRow(label: L("IP 类型", "IP Scope"), value: device.ipAddressScopeLabel, valueColor: .secondary)
                if let mac = device.macAddress {
                    InfoRow(label: "MAC", value: mac, mono: true, copyable: true)
                    InfoRow(
                        label: L("MAC 类型", "MAC Type"),
                        value: device.isLocallyAdministeredMAC
                            ? L("本地管理（随机 MAC）", "Locally Administered (Randomized)")
                            : L("全局唯一（厂商 OUI）", "Universally Administered (Vendor OUI)"),
                        valueColor: .secondary
                    )
                    if let prefix = device.macOUIPrefix {
                        InfoRow(label: "OUI", value: prefix, mono: true, valueColor: .secondary, copyable: true)
                    }
                } else {
                    InfoRow(label: "MAC", value: L("未获取（ARP 未返回）", "Unavailable (no ARP reply)"), valueColor: .secondary)
                }
                InfoRow(label: L("厂商", "Vendor"), value: device.vendor ?? L("未知（仅凭 IP 发现）", "Unknown (discovered by IP only)"), valueColor: device.vendor == nil ? .secondary : .primary)
                if let identification = device.identification {
                    InfoRow(label: L("设备型号", "Identification"), value: identification, copyable: true)
                }
                InfoRow(label: L("主机名", "Hostname"), value: device.hostname ?? "—", mono: device.hostname != nil, valueColor: device.hostname == nil ? .secondary : .primary)
                if let mdnsName = device.mdnsName {
                    InfoRow(label: L("mDNS 名称", "mDNS Name"), value: mdnsName, mono: true, copyable: true)
                }
                if let dnsName = device.dnsName {
                    InfoRow(label: L("DNS 名称", "DNS Name"), value: dnsName, mono: true, copyable: true)
                }
                if let smbName = device.smbName {
                    InfoRow(label: L("SMB 名称", "SMB Name"), value: smbName, copyable: true)
                }
                if let smbDomain = device.smbDomain {
                    InfoRow(label: L("SMB 域", "SMB Domain"), value: smbDomain, copyable: true)
                }
                if !device.ipv6LinkLocal.isEmpty {
                    InfoRow(
                        label: L("IPv6 本地链路", "IPv6 Link-Local"),
                        value: device.ipv6LinkLocal.joined(separator: "\n"),
                        mono: true,
                        copyable: true
                    )
                }
                if !device.ipv6Global.isEmpty {
                    InfoRow(
                        label: L("IPv6 全局", "IPv6 Global"),
                        value: device.ipv6Global.joined(separator: "\n"),
                        mono: true,
                        copyable: true
                    )
                }
                if let bonjourName = device.bonjourName, bonjourName != device.displayName {
                    InfoRow(label: L("Bonjour 名称", "Bonjour Name"), value: bonjourName)
                }
                if let subnet = model.selectedInterface?.network.cidr {
                    InfoRow(label: L("扫描子网", "Scanned Subnet"), value: subnet, mono: true, valueColor: .secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("发现方式", "Discovery Methods")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    FlowLayout(spacing: 6) {
                        ForEach(DiscoveryMethod.allCases, id: \.self) { method in
                            if device.discoveryMethods.contains(method) {
                                TagView(text: methodLabel(method), color: methodColor(method), icon: methodIcon(method))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var bonjourSection: some View {
        InspectorCard(title: L("Bonjour 服务", "Bonjour Services"), symbol: "bonjour", tint: Theme.blue, trailing: "\(device.bonjourServices.count)") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(device.bonjourServices) { service in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(service.friendlyType)
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer(minLength: 4)
                            if service.port > 0 {
                                Text(verbatim: ":\(service.port)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.blue)
                            }
                        }
                        Text("\(service.cleanedName) · \(service.type)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        let txt = service.txt.filter { !$0.value.isEmpty }
                        if !txt.isEmpty {
                            FlowLayout(spacing: 5) {
                                ForEach(txt.keys.sorted(), id: \.self) { key in
                                    Text("\(key)=\(txt[key] ?? "")")
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.055)))
                                        .lineLimit(1)
                                        .help("\(key)=\(txt[key] ?? "")")
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
                }
            }
        }
    }

    private var openPortsSection: some View {
        InspectorCard(title: L("开放端口", "Open Ports"), symbol: "cable.connector", tint: Theme.violet, trailing: "\(device.openPorts.count)") {
            if device.openPorts.isEmpty {
                Text(L("尚未发现开放端口。可以在下方扫描更多端口，或尝试“全部端口”。", "No open ports found yet. Scan more ports below, or try “All Ports”."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(device.sortedPorts.enumerated()), id: \.element.id) { index, port in
                        HStack(spacing: 9) {
                            Text(verbatim: "\(port.port)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                                .frame(minWidth: 46, alignment: .leading)
                            Text(port.displayService)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let latency = port.latencyMS {
                                Text(String(format: "%.1f ms", latency))
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            if model.addedPorts(for: device).contains(port.port) {
                                TagView(text: L("新增", "New"), color: Theme.green, icon: "sparkles")
                            }
                            TagView(text: "TCP", color: Theme.accent)
                        }
                        .padding(.vertical, 7)
                        if index < device.openPorts.count - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
            }
        }
    }

    // MARK: Service fingerprints

    private var fingerprintsSection: some View {
        let isScanningThisDevice = model.fingerprintIsScanning && model.fingerprintDeviceIP == device.ip
        return InspectorCard(
            title: L("服务指纹", "Service Fingerprints"),
            symbol: "touchid",
            tint: Theme.accent,
            trailing: device.fingerprints.isEmpty ? nil : "\(device.fingerprints.count)"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("读取开放端口的协议横幅、HTTP 响应与 TLS 证书信息，用于识别运行的服务并检查证书有效期。", "Read protocol banners, HTTP responses and TLS certificate details on open ports to identify services and check certificate expiry."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if isScanningThisDevice {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(model.fingerprintMessage.isEmpty ? L("正在识别服务指纹…", "Fingerprinting services…") : model.fingerprintMessage)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Button {
                            model.cancelFingerprintScan()
                        } label: {
                            Text(L("取消", "Cancel")).font(.system(size: 11.5, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.rose)
                    }
                } else {
                    Button {
                        model.startFingerprintScan()
                    } label: {
                        Label(
                            device.fingerprints.isEmpty ? L("识别服务指纹", "Identify Services") : L("重新识别", "Re-identify"),
                            systemImage: "touchid"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    .disabled(device.openPorts.isEmpty)
                    if device.openPorts.isEmpty {
                        Text(L("请先在下方执行端口扫描，发现开放端口后再识别服务。", "Run the port scan below first; services can be identified once open ports are found."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                if let error = model.fingerprintError, model.fingerprintDeviceIP == device.ip, !isScanningThisDevice {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.amber)
                        Text(error)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !device.fingerprints.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(device.fingerprints) { fingerprint in
                            fingerprintRow(fingerprint)
                        }
                    }
                }
            }
        }
    }

    private func fingerprintRow(_ fingerprint: ServiceFingerprint) -> some View {
        let serviceName = device.openPorts.first(where: { $0.port == fingerprint.port })?.displayService
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(verbatim: ":\(fingerprint.port)")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                if let serviceName, !serviceName.isEmpty {
                    Text(serviceName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if fingerprint.isTLS {
                    TagView(text: "TLS", color: Theme.blue, icon: "lock.fill")
                }
                if let days = fingerprint.daysUntilExpiry() {
                    if days < 0 {
                        TagView(text: L("证书已过期", "Expired"), color: Theme.rose, icon: "exclamationmark.triangle.fill")
                    } else if days <= 30 {
                        TagView(text: L("剩余 \(days) 天", "\(days) d left"), color: Theme.amber, icon: "clock")
                    } else {
                        TagView(text: L("证书有效", "Valid"), color: Theme.green, icon: "checkmark.shield")
                    }
                }
            }
            if let banner = fingerprint.banner, !banner.isEmpty {
                Text(banner)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let title = fingerprint.title, !title.isEmpty {
                fingerprintDetail(label: L("页面标题", "Page Title"), value: title)
            }
            if let server = fingerprint.server, !server.isEmpty {
                fingerprintDetail(label: "Server", value: server)
            }
            if let subject = fingerprint.tlsSubject, !subject.isEmpty {
                fingerprintDetail(label: L("证书主体", "Certificate Subject"), value: subject)
            }
            if let issuer = fingerprint.tlsIssuer, !issuer.isEmpty {
                fingerprintDetail(label: L("签发者", "Certificate Issuer"), value: issuer)
            }
            if let expiry = fingerprint.tlsNotAfter {
                fingerprintDetail(label: L("证书到期", "Certificate Expiry"), value: TimestampFormatter.dateTime(expiry))
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.035)))
    }

    private func fingerprintDetail(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .textSelection(.enabled)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func methodLabel(_ method: DiscoveryMethod) -> String {
        switch method {
        case .icmp: "ICMP Echo"
        case .arp: L("ARP 邻居", "ARP Neighbor")
        case .tcp: L("TCP 探测", "TCP Probe")
        case .bonjour: "Bonjour / mDNS"
        }
    }

    private func methodColor(_ method: DiscoveryMethod) -> Color {
        switch method {
        case .icmp: Theme.green
        case .arp: Theme.accent
        case .tcp: Theme.violet
        case .bonjour: Theme.blue
        }
    }

    private func methodIcon(_ method: DiscoveryMethod) -> String {
        switch method {
        case .icmp: "wave.3.right"
        case .arp: "arrow.triangle.branch"
        case .tcp: "cable.connector"
        case .bonjour: "bonjour"
        }
    }
}

private struct DevicePortScanSection: View {
    let device: DiscoveredDevice
    @Environment(LANScannerViewModel.self) private var model

    var body: some View {
        @Bindable var model = model
        return InspectorCard(title: L("端口深度扫描", "Deep Port Scan"), symbol: "scope", tint: Theme.amber) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(L("扫描范围", "Scan Range")).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        Spacer(minLength: 6)
                        Picker(L("扫描范围", "Scan Range"), selection: Binding(
                            get: { model.detailPreset },
                            set: { newValue in
                                model.detailPreset = newValue
                                model.detailError = nil
                                if !model.detailIsScanning {
                                    model.detailMessage = ""
                                    model.detailResultCount = 0
                                }
                            }
                        )) {
                            ForEach(PortScanPreset.allCases) { preset in
                                Label(preset.title, systemImage: preset.symbolName).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 170)
                        .disabled(model.detailIsScanning)
                    }

                    Text(model.detailPreset.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if model.detailPreset == .custom {
                        TextField(L("例如 80, 443, 8000-8100", "e.g. 80, 443, 8000-8100"), text: Binding(
                            get: { model.detailCustomText },
                            set: {
                                model.detailCustomText = $0
                                model.detailError = nil
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
                        .disabled(model.detailIsScanning)
                    }

                    if model.detailPreset == .full {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10.5)).foregroundStyle(Theme.amber)
                            Text(L("将探测 65,535 个 TCP 端口。对正常响应 RST 的设备通常只需数秒；若对方防火墙丢弃探测包则可能需要更久，可随时取消。", "This probes all 65,535 TCP ports. Devices that answer with RST usually finish in seconds; if a firewall drops probes it may take longer, and you can cancel at any time."))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if model.detailIsScanning {
                        Button {
                            model.cancelDetailScan()
                        } label: {
                            Label(L("取消扫描", "Cancel Scan"), systemImage: "stop.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.rose))

                        VStack(alignment: .leading, spacing: 6) {
                            ProgressPill(progress: model.detailProgress, tint: Theme.amber)
                            HStack {
                                Text(model.detailMessage)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(Int(model.detailProgress * 100))%")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.amber)
                            }
                        }
                    } else {
                        Button {
                            model.startDetailScan()
                        } label: {
                            Label(L("开始端口扫描", "Start Port Scan"), systemImage: "play.fill")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.amber, compact: true))
                    }

                    if let error = model.detailError {
                        ErrorBanner(message: error, tint: Theme.rose)
                    } else if !model.detailIsScanning, !model.detailMessage.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(model.detailResultCount > 0 ? Theme.green : .secondary)
                            Text(model.detailMessage)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
    }
}

struct InspectorCard<Content: View>: View {
    let title: String
    let symbol: String
    var tint: Color = Theme.accent
    var trailing: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
            }
            content
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.065), lineWidth: 1))
    }
}
