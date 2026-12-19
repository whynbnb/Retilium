import SwiftUI

struct DeviceInspectorView: View {
    @Environment(LANScannerViewModel.self) private var model

    var body: some View {
        if let device = model.selectedDevice {
            DeviceInspectorContent(device: device)
        } else {
            EmptyView()
        }
    }
}

private struct DeviceInspectorContent: View {
    let device: DiscoveredDevice
    @Environment(LANScannerViewModel.self) private var model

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
                factsRow
                infoSection
                if !device.bonjourServices.isEmpty {
                    bonjourSection
                }
                openPortsSection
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
                Text(device.displayName)
                    .font(.display(19, .bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(device.kind.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    if device.isGateway {
                        TagView(text: "默认网关", color: Theme.amber, icon: "arrow.triangle.branch")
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
                .help("复制 IP 地址")
            }
            Spacer(minLength: 6)
            Button {
                model.selectDevice(nil)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(PlainIconButtonStyle(tint: .secondary, size: 28))
            .help("关闭设备详情")
        }
    }

    private var factsRow: some View {
        HStack(spacing: 0) {
            fact(value: device.latencyMS.map { String(format: "%.1f", $0) } ?? "—", unit: "ms", label: "延迟", color: .primary)
            factDivider
            fact(value: "\(device.openPorts.count)", unit: "个", label: "开放端口", color: Theme.accent)
            factDivider
            fact(value: "\(device.bonjourServices.count)", unit: "项", label: "Bonjour", color: Theme.blue)
            factDivider
            fact(value: "\(device.discoveryMethods.count)", unit: "种", label: "发现方式", color: Theme.violet)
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

    // MARK: Sections

    private var infoSection: some View {
        InspectorCard(title: "设备信息", symbol: "info.circle", tint: Theme.accent) {
            VStack(spacing: 8) {
                InfoRow(label: "IP 地址", value: device.ip, mono: true, valueColor: Theme.accent, copyable: true)
                if let mac = device.macAddress {
                    InfoRow(label: "MAC 地址", value: mac, mono: true, copyable: true)
                } else {
                    InfoRow(label: "MAC 地址", value: "未获取（ARP 未返回）", valueColor: .secondary)
                }
                InfoRow(label: "厂商", value: device.vendor ?? "未知（仅凭 IP 发现）", valueColor: device.vendor == nil ? .secondary : .primary)
                InfoRow(label: "主机名", value: device.hostname ?? "—", mono: device.hostname != nil, valueColor: device.hostname == nil ? .secondary : .primary)
                if let bonjourName = device.bonjourName, bonjourName != device.displayName {
                    InfoRow(label: "Bonjour 名称", value: bonjourName)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("发现方式").font(.system(size: 12.5)).foregroundStyle(.secondary)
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
        InspectorCard(title: "Bonjour 服务", symbol: "bonjour", tint: Theme.blue, trailing: "\(device.bonjourServices.count)") {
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
                        let interestingTXT = service.txt.filter { !$0.value.isEmpty && ["model", "md", "fn", "ty", "rp", "am", "pk", "ver", "vs", "osvers", "srcvers"].contains($0.key) }
                        if !interestingTXT.isEmpty {
                            FlowLayout(spacing: 5) {
                                ForEach(interestingTXT.keys.sorted(), id: \.self) { key in
                                    Text("\(key)=\(interestingTXT[key] ?? "")")
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.055)))
                                        .lineLimit(1)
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
        InspectorCard(title: "开放端口", symbol: "cable.connector", tint: Theme.violet, trailing: "\(device.openPorts.count)") {
            if device.openPorts.isEmpty {
                Text("尚未发现开放端口。可以在下方扫描更多端口，或尝试“全部端口”。")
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

    private func methodLabel(_ method: DiscoveryMethod) -> String {
        switch method {
        case .icmp: "ICMP Echo"
        case .arp: "ARP 邻居"
        case .tcp: "TCP 探测"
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
        return InspectorCard(title: "端口深度扫描", symbol: "scope", tint: Theme.amber) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("扫描范围").font(.system(size: 12.5)).foregroundStyle(.secondary)
                        Spacer(minLength: 6)
                        Picker("扫描范围", selection: Binding(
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
                        TextField("例如 80, 443, 8000-8100", text: Binding(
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
                            Text("将探测 65,535 个 TCP 端口。对正常响应 RST 的设备通常只需数秒；若对方防火墙丢弃探测包则可能需要更久，可随时取消。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if model.detailIsScanning {
                        Button {
                            model.cancelDetailScan()
                        } label: {
                            Label("取消扫描", systemImage: "stop.fill").frame(maxWidth: .infinity)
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
                            Label("开始端口扫描", systemImage: "play.fill")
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
