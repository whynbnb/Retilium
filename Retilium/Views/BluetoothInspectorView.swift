import SwiftUI
import AppKit

struct BluetoothInspectorView: View {
    let device: BLEDevice?

    var body: some View {
        InspectorSidebarPanel {
            if let device {
                BluetoothInspectorContent(device: device)
                    .id(device.id)
            } else {
                InspectorEmptyState(
                    symbol: "dot.radiowaves.left.and.right",
                    title: L("选择一台设备", "Select a Device"),
                    message: L("点击任意蓝牙设备卡片，在这里查看广播数据、服务 UUID、厂商信息与实时信号强度。", "Click any Bluetooth device card to inspect its advertisement data, service UUIDs, vendor details and live signal strength here."),
                    tint: Theme.violet
                )
            }
        }
    }
}

private struct BluetoothInspectorContent: View {
    let device: BLEDevice
    @Environment(BluetoothScanner.self) private var bluetooth
    @State private var isEditingName = false
    @State private var draftName = ""

    private var signalColor: Color { Theme.signalColor(forRSSI: device.rssi) }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                header
                factsRow
                rssiTrendSection
                infoSection
                servicesSection
                if !device.serviceDataHex.isEmpty {
                    serviceDataSection
                }
                if !device.manufacturerDataHex.isEmpty {
                    manufacturerSection
                }
                noteCard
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
            IconBubble(symbol: device.symbolName, tint: Theme.violet, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                if isEditingName {
                    HStack(spacing: 5) {
                        TextField(L("自定义名称", "Custom name"), text: $draftName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.violet.opacity(0.55), lineWidth: 1))
                            .onSubmit { commitNameEdit() }
                        Button {
                            commitNameEdit()
                        } label: {
                            Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold))
                        }
                        .buttonStyle(PlainIconButtonStyle(tint: Theme.violet, size: 26))
                        .help(L("保存名称", "Save name"))
                        if bluetooth.alias(for: device.id) != nil {
                            Button {
                                bluetooth.renameDevice(device.id, to: "")
                                isEditingName = false
                            } label: {
                                Image(systemName: "arrow.uturn.backward").font(.system(size: 10.5, weight: .bold))
                            }
                            .buttonStyle(PlainIconButtonStyle(size: 26))
                            .help(L("恢复广播名称", "Restore broadcast name"))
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
                            .foregroundStyle(device.isUnnamed ? Color.secondary : Color.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            draftName = bluetooth.alias(for: device.id) ?? ""
                            isEditingName = true
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L("编辑显示名称（会记住）", "Edit display name (remembered)"))
                    }
                }
                HStack(spacing: 6) {
                    if bluetooth.alias(for: device.id) != nil {
                        TagView(text: L("自定义名称", "Custom Name"), color: Theme.violet, icon: "pencil")
                    }
                    if device.isConnectable {
                        TagView(text: L("可连接", "Connectable"), color: Theme.accent, icon: "link")
                    }
                    TagView(text: device.companyLabel, color: .secondary, icon: "building.2")
                }
                Button {
                    copyToPasteboard(device.id.uuidString)
                } label: {
                    HStack(spacing: 5) {
                        Text(device.shortIdentifier)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Image(systemName: "doc.on.doc").font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.violet)
                }
                .buttonStyle(.plain)
                .help(L("复制设备标识符", "Copy device identifier"))
            }
            Spacer(minLength: 0)
        }
    }

    private func commitNameEdit() {
        bluetooth.renameDevice(device.id, to: draftName)
        isEditingName = false
    }

    private var rssiTrendSection: some View {
        let samples = bluetooth.rssiHistory(for: device.id)
        return InspectorCard(
            title: L("信号趋势", "Signal Trend"),
            symbol: "waveform.path.ecg",
            tint: Theme.violet,
            trailing: samples.isEmpty ? nil : "\(samples.count)"
        ) {
            VStack(alignment: .leading, spacing: 6) {
                RSSISparkline(samples: samples, tint: Theme.violet, onDark: false)
                    .frame(height: 78)
                HStack(spacing: 8) {
                    Text(L("约每秒采集 1 个样本，最多保留最近 60 个", "About one sample per second, latest 60 kept"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let low = samples.map(\.rssi).min(), let high = samples.map(\.rssi).max() {
                        Text("\(low) ~ \(high) dBm")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var factsRow: some View {
        InspectorFactsRow {
            InspectorFact(value: "\(device.rssi)", unit: "dBm", label: L("信号强度", "RSSI"), color: signalColor)
            InspectorFactDivider()
            InspectorFact(value: SignalQuality.label(forRSSI: device.rssi), label: L("信号质量", "Quality"), color: signalColor)
            InspectorFactDivider()
            InspectorFact(value: device.txPower.map(String.init) ?? "—", unit: device.txPower == nil ? "" : "dBm", label: "TX Power", color: .primary)
            InspectorFactDivider()
            InspectorFact(value: "\(device.advertisementCount)", label: L("广播次数", "Advertisements"), color: Theme.violet)
        }
    }

    // MARK: Sections

    private var infoSection: some View {
        InspectorCard(title: L("设备信息", "Device Details"), symbol: "dot.radiowaves.left.and.right", tint: Theme.violet) {
            VStack(spacing: 8) {
                InfoRow(
                    label: L("名称", "Name"),
                    value: device.displayName,
                    valueColor: device.isUnnamed ? .secondary : .primary,
                    copyable: !device.isUnnamed
                )
                if let localName = device.localName, !localName.isEmpty {
                    InfoRow(label: L("广播本地名", "Local Name"), value: localName, copyable: true)
                }
                InfoRow(label: L("标识符", "Identifier"), value: device.id.uuidString, mono: true, copyable: true)
                InfoRow(label: L("厂商", "Vendor"), value: device.companyLabel, valueColor: device.manufacturerName == nil ? .secondary : .primary)
                if let manufacturerID = device.manufacturerID {
                    InfoRow(label: L("厂商 ID", "Company ID"), value: String(format: "0x%04X", manufacturerID), mono: true)
                }
                InfoRow(label: L("信号强度", "RSSI"), value: "\(device.rssi) dBm", mono: true, valueColor: signalColor)
                if let average = device.averageRSSI {
                    InfoRow(label: L("平均信号强度", "Average RSSI"), value: "\(average) dBm", mono: true, valueColor: signalColor)
                }
                if let range = device.rssiRangeText {
                    InfoRow(label: L("信号范围", "RSSI Range"), value: range, mono: true, valueColor: .secondary)
                }
                InfoRow(label: L("信号质量", "Signal Quality"), value: SignalQuality.label(forRSSI: device.rssi), valueColor: signalColor)
                if let txPower = device.txPower {
                    InfoRow(label: "TX Power", value: "\(txPower) dBm", mono: true)
                }
                if let distance = device.estimatedDistanceMeters {
                    InfoRow(
                        label: L("估算距离", "Est. Distance"),
                        value: distance > 20 ? "> 20 m" : String(format: L("约 %.1f m", "~%.1f m"), distance),
                        mono: true
                    )
                }
                InfoRow(
                    label: L("可连接", "Connectable"),
                    value: device.isConnectable ? L("是", "Yes") : L("否", "No"),
                    valueColor: device.isConnectable ? Theme.accent : .secondary
                )
                InfoRow(label: L("首次发现", "First Seen"), value: TimestampFormatter.dateTime(device.firstSeen), mono: true)
                InfoRow(label: L("最近发现", "Last Seen"), value: TimestampFormatter.dateTime(device.lastSeen), mono: true)
                InfoRow(label: L("广播次数", "Advertisements"), value: "\(device.advertisementCount)", mono: true)
                if let rate = device.advertisementRatePerSecond {
                    InfoRow(
                        label: L("平均广播速率", "Avg. Adv. Rate"),
                        value: L(String(format: "%.2f 次/秒", rate), String(format: "%.2f adv/s", rate)),
                        mono: true
                    )
                }
                if let interval = device.averageAdvertisementIntervalMS {
                    InfoRow(label: L("平均广播间隔", "Avg. Interval"), value: String(format: "%.0f ms", interval), mono: true)
                }
            }
        }
    }

    private var servicesSection: some View {
        InspectorCard(
            title: L("广播服务", "Advertised Services"),
            symbol: "square.stack.3d.up",
            tint: Theme.blue,
            trailing: "\(device.serviceUUIDs.count + device.solicitedServiceUUIDs.count)"
        ) {
            if device.serviceUUIDs.isEmpty && device.solicitedServiceUUIDs.isEmpty {
                Text(L("该设备未广播服务 UUID。", "This device does not advertise any service UUIDs."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(device.serviceUUIDs.enumerated()), id: \.offset) { index, uuid in
                        serviceRow(uuid: uuid, solicited: false)
                        if index < device.serviceUUIDs.count - 1 || !device.solicitedServiceUUIDs.isEmpty {
                            Divider().opacity(0.5)
                        }
                    }
                    if !device.solicitedServiceUUIDs.isEmpty {
                        Text(L("请求服务 (Solicited)", "Solicited Services"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 6)
                        ForEach(Array(device.solicitedServiceUUIDs.enumerated()), id: \.offset) { index, uuid in
                            serviceRow(uuid: uuid, solicited: true)
                            if index < device.solicitedServiceUUIDs.count - 1 {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func serviceRow(uuid: String, solicited: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(BluetoothCatalog.serviceName(uuid: uuid))
                    .font(.system(size: 12.5, weight: .semibold))
                if solicited {
                    TagView(text: L("请求", "Solicited"), color: Theme.blue)
                }
            }
            Text(uuid)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
    }

    private var serviceDataSection: some View {
        let rows = device.serviceDataRows
        return InspectorCard(
            title: L("服务数据", "Service Data"),
            symbol: "shippingbox",
            tint: Theme.green,
            trailing: "\(rows.count)"
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(BluetoothCatalog.serviceName(uuid: row.uuid))
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(row.uuid)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                        Text(row.hex)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 7)
                    if index < rows.count - 1 {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
    }

    private var manufacturerSection: some View {
        InspectorCard(
            title: L("厂商数据", "Manufacturer Data"),
            symbol: "building.2",
            tint: Theme.amber,
            trailing: "\(device.manufacturerDataByteCount) B"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("原始数据（前 2 字节为厂商 ID）", "Raw data (first 2 bytes = Company ID)"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(device.manufacturerDataHex)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !device.manufacturerPayloadHex.isEmpty {
                    Text(L("负载数据", "Payload"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(device.manufacturerPayloadHex)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    copyToPasteboard(device.manufacturerDataHex)
                } label: {
                    Label(L("复制十六进制数据", "Copy Hex Data"), systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
    }

    private var noteCard: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle.fill").font(.system(size: 10.5)).foregroundStyle(Theme.violet)
            Text(L("RSSI 越接近 0 dBm 表示信号越强。估算距离基于 TX Power 与 RSSI，仅作粗略参考。", "RSSI closer to 0 dBm means a stronger signal. Estimated distance is based on TX Power and RSSI and is only a rough guide."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }
}
