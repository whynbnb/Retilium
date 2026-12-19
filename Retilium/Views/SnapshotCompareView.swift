import SwiftUI

/// Sheet that compares two saved LAN scan snapshots side by side.
struct SnapshotCompareView: View {
    @Environment(LANScannerViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var beforeID: UUID?
    @State private var afterID: UUID?

    private var before: ScanSnapshot? { model.snapshots.first { $0.id == beforeID } }
    private var after: ScanSnapshot? { model.snapshots.first { $0.id == afterID } }
    private var diff: SnapshotDiff? {
        guard let before, let after else { return nil }
        return ScanSnapshotDiff.compare(before: before, after: after)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                IconBubble(symbol: "rectangle.split.2x1", tint: Theme.blue, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("对比扫描快照", "Compare Scan Snapshots"))
                        .font(.display(19, .bold))
                    Text(L("比较两次已保存的局域网扫描，查看新增、消失与端口变化的设备。", "Compare two saved LAN scans to see added, removed and changed devices."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button(L("完成", "Done")) { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    if model.snapshots.isEmpty {
                        GlassCard {
                            EmptyStateView(
                                symbol: "camera.aperture",
                                title: L("尚未保存快照", "No Snapshots Saved"),
                                message: L("在局域网页面打开“导出”菜单，选择“保存当前快照”，即可保存扫描结果供之后对比。", "Open the Export menu on the LAN page and choose “Save Current Snapshot” to keep a scan for later comparison.")
                            )
                        }
                    } else {
                        pickerRow
                        if let diff {
                            summaryRow(diff)
                            if diff.isEmpty {
                                HStack(spacing: 9) {
                                    Image(systemName: "checkmark.seal.fill").font(.system(size: 14)).foregroundStyle(Theme.green)
                                    Text(L("两次快照的设备与开放端口完全一致。", "Both snapshots contain exactly the same devices and open ports."))
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.green.opacity(0.07)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.green.opacity(0.18), lineWidth: 1))
                            } else {
                                if !diff.added.isEmpty { addedSection(diff.added) }
                                if !diff.removed.isEmpty { removedSection(diff.removed) }
                                if !diff.changed.isEmpty { changedSection(diff.changed) }
                            }
                        } else {
                            Text(L("请选择两个快照进行对比。", "Choose two snapshots to compare."))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        savedSnapshotsSection
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 800, height: 600)
        .task {
            syncSelection(initial: true)
        }
        .onChange(of: model.snapshots.map(\.id)) { _, _ in
            syncSelection(initial: false)
        }
    }

    // MARK: Selection

    private func syncSelection(initial: Bool) {
        let ids = Set(model.snapshots.map(\.id))
        if initial || beforeID == nil || !ids.contains(beforeID!) {
            if model.snapshots.count >= 2 {
                beforeID = model.snapshots[1].id
            } else {
                beforeID = model.snapshots.first?.id
            }
        }
        if initial || afterID == nil || !ids.contains(afterID!) || (afterID == beforeID && initial) {
            afterID = model.snapshots.first?.id
        }
    }

    private func snapshotLabel(_ snapshot: ScanSnapshot) -> String {
        "\(TimestampFormatter.dateTime(snapshot.createdAt)) · \(snapshot.subnet) · \(L("\(snapshot.devices.count) 台设备", "\(snapshot.devices.count) devices"))"
    }

    private var pickerRow: some View {
        HStack(alignment: .bottom, spacing: 12) {
            snapshotPicker(title: L("基准快照 A", "Baseline Snapshot A"), selection: $beforeID)
            Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
            snapshotPicker(title: L("对比快照 B", "Newer Snapshot B"), selection: $afterID)
        }
    }

    private func snapshotPicker(title: String, selection: Binding<UUID?>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                ForEach(model.snapshots) { snapshot in
                    Text(snapshotLabel(snapshot)).tag(Optional(snapshot.id))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
    }

    // MARK: Summary & diff sections

    private func summaryRow(_ diff: SnapshotDiff) -> some View {
        HStack(spacing: 10) {
            summaryCard(title: L("新增设备", "Added"), value: diff.added.count, tint: Theme.green, symbol: "plus.circle.fill")
            summaryCard(title: L("消失设备", "Removed"), value: diff.removed.count, tint: Theme.rose, symbol: "minus.circle.fill")
            summaryCard(title: L("发生变化", "Changed"), value: diff.changed.count, tint: Theme.amber, symbol: "arrow.triangle.2.circlepath")
            summaryCard(title: L("保持不变", "Unchanged"), value: diff.unchangedCount, tint: .secondary, symbol: "equal.circle.fill")
        }
    }

    private func summaryCard(title: String, value: Int, tint: Color, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(value)")
                    .font(.display(19, .bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
    }

    private func sectionHeader(symbol: String, title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text("\(count)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            Spacer()
        }
    }

    private func addedSection(_ devices: [SnapshotDevice]) -> some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader(symbol: "plus.circle.fill", title: L("新增设备", "Added Devices"), count: devices.count, tint: Theme.green)
                ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { Divider().opacity(0.5) }
                    deviceRow(device, tint: Theme.green, symbol: "plus")
                }
            }
        }
    }

    private func removedSection(_ devices: [SnapshotDevice]) -> some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader(symbol: "minus.circle.fill", title: L("消失设备", "Removed Devices"), count: devices.count, tint: Theme.rose)
                ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { Divider().opacity(0.5) }
                    deviceRow(device, tint: Theme.rose, symbol: "minus")
                }
            }
        }
    }

    private func deviceRow(_ device: SnapshotDevice, tint: Color, symbol: String) -> some View {
        HStack(alignment: .center, spacing: 9) {
            IconBubble(symbol: device.isLocal ? "desktopcomputer" : (device.isGateway ? "wifi.router" : "circle"), tint: tint, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(device.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    if device.isGateway { TagView(text: L("网关", "Gateway"), color: Theme.amber) }
                    if device.isLocal { TagView(text: L("本机", "This Mac"), color: Theme.accent) }
                }
                Text(device.macAddress.map { "\(device.ip) · \($0)" } ?? device.ip)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            portChips(device.openPorts, tint: Theme.secondaryLabelTint, prefix: "")
        }
    }

    private func changedSection(_ changes: [SnapshotDeviceDelta]) -> some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader(symbol: "arrow.triangle.2.circlepath", title: L("发生变化的设备", "Changed Devices"), count: changes.count, tint: Theme.amber)
                ForEach(Array(changes.enumerated()), id: \.element.id) { index, change in
                    if index > 0 { Divider().opacity(0.5) }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(change.after.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            Text(change.after.ip)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                            Spacer(minLength: 6)
                            if change.hasAnyChange {
                                TagView(text: L("有变化", "Changed"), color: Theme.amber)
                            }
                        }
                        if change.nameChanged {
                            changeLine(L("名称", "Name"), before: change.before.name, after: change.after.name)
                        }
                        if change.ipChanged {
                            changeLine("IP", before: change.before.ip, after: change.after.ip)
                        }
                        if !change.addedPorts.isEmpty || !change.removedPorts.isEmpty {
                            HStack(spacing: 6) {
                                Text(L("开放端口", "Open Ports"))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 60, alignment: .leading)
                                FlowLayout(spacing: 5) {
                                    ForEach(change.removedPorts, id: \.self) { port in
                                        portTag(port, prefix: "−", tint: Theme.rose)
                                    }
                                    ForEach(change.addedPorts, id: \.self) { port in
                                        portTag(port, prefix: "+", tint: Theme.green)
                                    }
                                }
                            }
                        }
                        if change.before.vendor != change.after.vendor, !change.nameChanged, !change.ipChanged, change.addedPorts.isEmpty, change.removedPorts.isEmpty {
                            changeLine(L("厂商", "Vendor"), before: change.before.vendor ?? "—", after: change.after.vendor ?? "—")
                        }
                    }
                }
            }
        }
    }

    private func changeLine(_ label: String, before: String, after: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .leading)
            Text(before)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .strikethrough(true, color: Theme.rose.opacity(0.7))
                .lineLimit(1)
            Image(systemName: "arrow.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary)
            Text(after)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.green)
                .lineLimit(1)
        }
    }

    private func portChips(_ ports: [Int], tint: Color, prefix: String) -> some View {
        HStack(spacing: 4) {
            if ports.isEmpty {
                Text("—").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                ForEach(ports.prefix(5), id: \.self) { port in
                    portTag(port, prefix: prefix, tint: tint)
                }
                if ports.count > 5 {
                    Text("+\(ports.count - 5)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func portTag(_ port: Int, prefix: String, tint: Color) -> some View {
        Text(verbatim: "\(prefix)\(port)")
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.11)))
    }

    // MARK: Saved snapshots management

    private var savedSnapshotsSection: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader(symbol: "clock.arrow.circlepath", title: L("已保存快照", "Saved Snapshots"), count: model.snapshots.count, tint: Theme.blue)
                ForEach(Array(model.snapshots.enumerated()), id: \.element.id) { index, snapshot in
                    if index > 0 { Divider().opacity(0.5) }
                    HStack(spacing: 8) {
                        Image(systemName: snapshot.id == beforeID ? "a.circle.fill" : (snapshot.id == afterID ? "b.circle.fill" : "circle"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(snapshot.id == beforeID || snapshot.id == afterID ? Theme.blue : .secondary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(TimestampFormatter.dateTime(snapshot.createdAt))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            Text("\(snapshot.subnet) · \(snapshot.interfaceName) · \(L("\(snapshot.devices.count) 台设备", "\(snapshot.devices.count) devices"))")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 6)
                        Button {
                            model.deleteSnapshot(snapshot.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("删除此快照", "Delete this snapshot"))
                    }
                }
            }
        }
    }
}

private extension Theme {
    /// Neutral chip tint that adapts to the current appearance.
    static var secondaryLabelTint: Color { .secondary }
}
