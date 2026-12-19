import SwiftUI
import AppKit

struct PortInspectorView: View {
    @Environment(LocalPortsViewModel.self) private var model

    var body: some View {
        InspectorSidebarPanel {
            if let entry = model.selectedEntry {
                PortInspectorContent(entry: entry)
                    .id(entry.id)
            } else {
                InspectorEmptyState(
                    symbol: "list.bullet.rectangle.portrait",
                    title: L("选择一个端口", "Select a Port"),
                    message: L("点击端口列表中的任意一行，在这里查看占用进程、可执行文件、用户与绑定地址。", "Click any row in the port list to inspect its owning process, executable, user and bind addresses here.")
                )
            }
        }
    }
}

private struct PortInspectorContent: View {
    let entry: LocalPortEntry

    private var tint: Color {
        entry.transport == .tcp ? Theme.accent : Theme.amber
    }

    private var isSystemProcess: Bool {
        entry.pid < 500 || entry.user == "root" || entry.user.hasPrefix("_")
    }

    private var endpointText: String {
        "\(entry.transport.rawValue) :\(entry.port)"
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                header
                factsRow
                portSection
                processSection
                bindingsSection
                actionsSection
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
            processIcon
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.processName)
                    .font(.display(19, .bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    TagView(text: entry.transport.rawValue, color: tint)
                    if !entry.service.isEmpty {
                        TagView(text: entry.service, color: .secondary)
                    }
                    if isSystemProcess {
                        TagView(text: L("系统进程", "System Process"), color: Theme.violet)
                    }
                }
                Button {
                    copyToPasteboard(endpointText)
                } label: {
                    HStack(spacing: 5) {
                        Text(endpointText)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Image(systemName: "doc.on.doc").font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(tint)
                }
                .buttonStyle(.plain)
                .help(L("复制协议与端口", "Copy protocol and port"))
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var processIcon: some View {
        if let icon = ProcessIconCache.icon(for: entry.pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 46, height: 46)
        } else {
            IconBubble(symbol: entry.pid < 500 ? "gearshape.2.fill" : "terminal.fill", tint: tint, size: 46)
        }
    }

    private var factsRow: some View {
        InspectorFactsRow {
            InspectorFact(value: "\(entry.port)", label: L("端口", "Port"), color: tint)
            InspectorFactDivider()
            InspectorFact(value: entry.transport.rawValue, label: L("协议", "Protocol"), color: tint)
            InspectorFactDivider()
            InspectorFact(value: "\(entry.pid)", label: "PID", color: .primary)
            InspectorFactDivider()
            InspectorFact(value: "\(entry.addresses.count)", unit: L("个", ""), label: L("绑定地址", "Addresses"), color: Theme.blue)
        }
    }

    // MARK: Sections

    private var portSection: some View {
        InspectorCard(title: L("端口信息", "Port Details"), symbol: "number.circle", tint: tint) {
            VStack(spacing: 8) {
                InfoRow(label: L("端口", "Port"), value: "\(entry.port)", mono: true, valueColor: tint, copyable: true)
                InfoRow(label: L("协议", "Protocol"), value: entry.transport.rawValue, mono: true)
                InfoRow(label: L("套接字状态", "Socket State"), value: entry.transportStateLabel)
                InfoRow(label: L("识别服务", "Service"), value: entry.service.isEmpty ? "—" : entry.service, valueColor: entry.service.isEmpty ? .secondary : .primary)
                InfoRow(label: L("绑定范围", "Bind Scope"), value: entry.bindScopeLabel)
                InfoRow(label: L("地址族", "Address Family"), value: entry.addressFamilyLabel, mono: true)
                InfoRow(
                    label: L("文件描述符", "File Descriptors"),
                    value: entry.fileDescriptors.isEmpty ? "—" : entry.fileDescriptors.map(String.init).joined(separator: ", "),
                    mono: true,
                    valueColor: entry.fileDescriptors.isEmpty ? .secondary : .primary
                )
                InfoRow(
                    label: L("扫描范围", "Scan Scope"),
                    value: entry.isPrivilegedScan ? L("全部进程（管理员）", "All Processes (Administrator)") : L("当前用户", "Current User"),
                    valueColor: .secondary
                )
            }
        }
    }

    private var processSection: some View {
        InspectorCard(title: L("进程信息", "Process"), symbol: "gearshape.2", tint: Theme.violet) {
            VStack(spacing: 8) {
                InfoRow(label: L("进程名", "Process"), value: entry.processName, copyable: true)
                InfoRow(label: "PID", value: "\(entry.pid)", mono: true, copyable: true)
                if let ppid = entry.parentPID {
                    InfoRow(
                        label: L("父进程", "Parent"),
                        value: entry.parentProcessName.map { "\($0) (PID \(ppid))" } ?? "PID \(ppid)",
                        mono: entry.parentProcessName == nil,
                        copyable: true
                    )
                } else {
                    InfoRow(label: L("父进程", "Parent"), value: "—", valueColor: .secondary)
                }
                InfoRow(label: L("运行用户", "User"), value: entry.user, copyable: true)
                if let started = entry.processStartedAt {
                    InfoRow(label: L("启动时间", "Started"), value: TimestampFormatter.dateTime(started), mono: true)
                }
                if let path = entry.executablePath {
                    InfoRow(label: L("可执行文件", "Executable"), value: path, mono: true, copyable: true)
                } else {
                    InfoRow(label: L("可执行文件", "Executable"), value: L("未获取", "Unavailable"), valueColor: .secondary)
                }
                if let bundle = entry.bundleIdentifier {
                    InfoRow(label: "Bundle ID", value: bundle, mono: true, copyable: true)
                }
            }
        }
    }

    private var bindingsSection: some View {
        InspectorCard(title: L("绑定地址", "Bind Addresses"), symbol: "network", tint: Theme.blue, trailing: "\(entry.addresses.count)") {
            VStack(spacing: 0) {
                ForEach(Array(entry.addresses.enumerated()), id: \.offset) { index, address in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(address)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Text("\(LocalPortEntry.addressFamily(address)) · \(addressScope(address))")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            copyToPasteboard(address)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("复制地址", "Copy address"))
                    }
                    .padding(.vertical, 7)
                    if index < entry.addresses.count - 1 {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
    }

    private func addressScope(_ address: String) -> String {
        if address == "*" || address == "0.0.0.0" || address == "::" {
            return L("所有接口", "All Interfaces")
        }
        if LocalPortEntry.isLoopbackAddress(address) {
            return L("仅本机回环", "Loopback Only")
        }
        return L("指定地址", "Specific Address")
    }

    private var actionsSection: some View {
        VStack(spacing: 8) {
            Button {
                copyToPasteboard("\(entry.processName) (PID \(entry.pid)) · \(entry.transport.rawValue) :\(entry.port) · \(entry.addresses.joined(separator: ", "))")
            } label: {
                Label(L("复制完整信息", "Copy Full Info"), systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(compact: true))

            if let path = entry.executablePath {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } label: {
                    Label(L("在访达中显示可执行文件", "Reveal Executable in Finder"), systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
            }

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            } label: {
                Label(L("打开“活动监视器”", "Open Activity Monitor"), systemImage: "waveform.path.ecg")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(compact: true))
        }
    }
}
