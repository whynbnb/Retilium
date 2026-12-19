import SwiftUI
import AppKit

struct LocalPortsView: View {
    @Environment(LocalPortsViewModel.self) private var model

    var body: some View {
        @Bindable var model = model
        // The table fills the remaining height instead of participating in an outer ScrollView.
        // GeometryReader pins this screen to the exact available size so its minimum height can
        // never push the window's split-view layout taller than the visible window (which would
        // otherwise shift the sidebar footer below the window edge).
        return GeometryReader { proxy in
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 28)
                    .padding(.top, 22)
                    .padding(.bottom, 14)

                VStack(alignment: .leading, spacing: 14) {
                    if let error = model.errorMessage {
                        ErrorBanner(
                            message: error,
                            onDismiss: { model.errorMessage = nil },
                            tint: model.entries.isEmpty ? Theme.rose : Theme.amber
                        )
                    }
                    statsStrip
                    filterBar
                    tableCard
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 26)
                .frame(maxWidth: 1360, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .task {
            await model.loadIfNeeded()
        }
    }

    // MARK: Header

    private var header: some View {
        PageHeader(title: L("本机端口", "Local Ports"), subtitle: headerSubtitle, symbol: AppSection.ports.symbol) {
            HStack(spacing: 9) {
                scopeSelector
                if model.isScanning {
                    Button {
                        model.cancel()
                    } label: {
                        Label(L("取消", "Cancel"), systemImage: "stop.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.rose))
                } else {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut("r", modifiers: [.command])
                    .help(model.isPrivileged ? L("刷新端口占用（管理员模式会再次请求授权）", "Refresh port ownership (administrator mode asks for authorization again)") : L("刷新端口占用（⌘R）", "Refresh port ownership (⌘R)"))
                }
            }
        }
    }

    private var headerSubtitle: String {
        if model.isScanning {
            return model.includeSystemProcesses ? L("正在等待管理员授权并读取全部进程的端口…", "Waiting for administrator authorization to read ports for all processes…") : L("正在读取当前用户可见的端口占用…", "Reading ports visible to the current user…")
        }
        guard let updated = model.lastUpdated else {
            return L("查看本机正在监听的 TCP 端口与绑定的 UDP 端口，精确定位占用它们的进程与 PID。", "Inspect local TCP listening ports and bound UDP ports, and identify the processes and PIDs that own them.")
        }
        return L("共 \(model.entries.count) 个监听 / 绑定 · TCP \(model.tcpCount) · UDP \(model.udpCount) · \(model.processCount) 个进程 · 更新于 \(TimestampFormatter.time(updated))", "\(model.entries.count) listeners / binds · TCP \(model.tcpCount) · UDP \(model.udpCount) · \(model.processCount) processes · updated \(TimestampFormatter.time(updated))")
    }

    private var scopeSelector: some View {
        HStack(spacing: 2) {
            scopeButton(title: L("当前用户", "Current User"), symbol: "person.fill", active: !model.isPrivileged && !model.includeSystemProcesses, tint: Theme.accent) {
                model.setScope(includeSystem: false)
            }
            scopeButton(title: L("全部进程", "All Processes"), symbol: "lock.fill", active: model.isPrivileged || model.includeSystemProcesses, tint: Theme.violet) {
                model.setScope(includeSystem: true)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
        .help(L("“全部进程”会以管理员权限运行系统自带的 lsof，并在结束时立即退出；不会安装任何后台服务。", "“All Processes” runs the built-in lsof once with administrator privileges and exits immediately; no background service is installed."))
        .disabled(model.isScanning)
    }

    private func scopeButton(title: String, symbol: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(active ? Color.white : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background {
                if active {
                    Capsule().fill(tint)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Summary

    private var statsStrip: some View {
        GlassCard(padding: 13, radius: 12) {
            HStack(spacing: 10) {
                statTile(symbol: "list.bullet.rectangle.portrait", tint: Theme.accent, label: L("全部条目", "All Entries"), value: "\(model.entries.count)")
                statDivider
                statTile(symbol: "cable.connector", tint: Theme.green, label: L("TCP 监听", "TCP Listeners"), value: "\(model.tcpCount)")
                statDivider
                statTile(symbol: "dot.radiowaves.left.and.right", tint: Theme.amber, label: L("UDP 绑定", "UDP Binds"), value: "\(model.udpCount)")
                statDivider
                statTile(symbol: "app.badge", tint: Theme.violet, label: L("占用进程", "Processes"), value: "\(model.processCount)")
                statDivider
                HStack(spacing: 10) {
                    IconBubble(symbol: model.isPrivileged ? "lock.open.fill" : "lock.fill", tint: model.isPrivileged ? Theme.violet : .secondary, size: 31)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("扫描范围", "Scope")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                        Text(model.isPrivileged ? L("全部进程（含 root）", "All processes (incl. root)") : L("当前用户可见进程", "Visible to current user"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func statTile(symbol: String, tint: Color, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            IconBubble(symbol: symbol, tint: tint, size: 31)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                Text(value).font(.display(17, .bold)).monospacedDigit()
            }
            Spacer(minLength: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1, height: 30)
    }

    // MARK: Filters

    private var filterBar: some View {
        @Bindable var model = model
        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                TextField(L("搜索端口、进程名、PID、用户、地址或服务…", "Search port, process, PID, user, address or service…"), text: $model.searchText)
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

            HStack(spacing: 2) {
                ForEach(PortTransportFilter.allCases) { filter in
                    let active = model.transportFilter == filter
                    Button {
                        model.transportFilter = filter
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(active ? Color.white : Color.secondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background {
                                if active {
                                    Capsule().fill(filter == .udp ? Theme.amber : Theme.accent)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))

            Text(L("\(model.visibleEntries.count) 条", "\(model.visibleEntries.count) rows"))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 48, alignment: .trailing)
        }
    }

    // MARK: Table

    private var tableCard: some View {
        GlassCard(padding: 0, radius: 12) {
            VStack(spacing: 0) {
                tableHeader
                Divider().opacity(0.6)
                if model.visibleEntries.isEmpty {
                    emptyTable
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.visibleEntries.enumerated()), id: \.element.id) { index, entry in
                                PortRowView(entry: entry, isAlternate: index % 2 == 1)
                                if index < model.visibleEntries.count - 1 {
                                    Divider().opacity(0.42).padding(.leading, 14)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxHeight: .infinity)
    }

    private var tableHeader: some View {
        HStack(spacing: 10) {
            Text(L("端口", "Port")).frame(width: 68, alignment: .leading)
            Text(L("协议", "Proto")).frame(width: 50, alignment: .leading)
            Text(L("进程", "Process")).frame(maxWidth: .infinity, alignment: .leading)
            Text("PID").frame(width: 64, alignment: .leading)
            Text(L("用户", "User")).frame(width: 76, alignment: .leading)
            Text(L("绑定地址", "Bind Address")).frame(width: 174, alignment: .leading)
            Text(L("识别服务", "Service")).frame(width: 112, alignment: .leading)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.025))
    }

    @ViewBuilder
    private var emptyTable: some View {
        if model.isScanning && model.entries.isEmpty {
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text(model.includeSystemProcesses ? L("正在等待管理员授权并读取全部进程…", "Waiting for administrator authorization to read all processes…") : L("正在读取端口占用…", "Reading port ownership…"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.hasScanned && !model.entries.isEmpty {
            EmptyStateView(
                symbol: "magnifyingglass",
                title: L("没有匹配的端口", "No Matching Ports"),
                message: L("尝试清空搜索条件或切换协议筛选。", "Try clearing the search or switching the protocol filter."),
                actionTitle: L("清除筛选", "Clear Filters"),
                action: {
                    model.searchText = ""
                    model.transportFilter = .all
                }
            )
            .frame(maxHeight: .infinity)
        } else if model.hasScanned {
            EmptyStateView(
                symbol: "checkmark.seal",
                title: L("没有发现监听端口", "No Listening Ports Found"),
                message: L("当前权限范围内没有正在监听的 TCP 端口或已绑定的 UDP 端口。", "No TCP listeners or bound UDP ports were found within the current permissions."),
                actionTitle: L("重新扫描", "Scan Again"),
                action: { Task { await model.refresh() } }
            )
            .frame(maxHeight: .infinity)
        } else {
            EmptyStateView(
                symbol: "list.bullet.rectangle.portrait",
                title: L("尚未扫描端口", "Ports Not Scanned Yet"),
                message: L("点击“刷新”读取本机端口占用情况。", "Click “Refresh” to read local port ownership."),
                actionTitle: L("开始扫描", "Start Scan"),
                action: { Task { await model.refresh() } }
            )
            .frame(maxHeight: .infinity)
        }
    }
}

private struct PortRowView: View {
    let entry: LocalPortEntry
    let isAlternate: Bool
    @State private var hovering = false

    private var tint: Color {
        entry.transport == .tcp ? Theme.accent : Theme.amber
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(entry.port)")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
                .frame(width: 68, alignment: .leading)

            TagView(text: entry.transport.rawValue, color: tint, filled: hovering)
                .frame(width: 50, alignment: .leading)

            HStack(spacing: 7) {
                processIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.processName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    if let path = entry.executablePath {
                        Text(path)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(entry.executablePath ?? entry.processName)

            Text(verbatim: "\(entry.pid)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)

            Text(entry.user)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 76, alignment: .leading)

            Text(entry.addresses.joined(separator: ", "))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 174, alignment: .leading)
                .help(entry.addresses.joined(separator: "\n"))

            Text(entry.service.isEmpty ? "—" : entry.service)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(entry.service.isEmpty ? Color.secondary.opacity(0.6) : Color.primary.opacity(0.82))
                .lineLimit(1)
                .frame(width: 112, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(hovering ? Theme.accent.opacity(0.065) : (isAlternate ? Color.primary.opacity(0.018) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button(L("复制端口 \(entry.port)", "Copy Port \(entry.port)")) { copyToPasteboard("\(entry.port)") }
            Button(L("复制 PID \(entry.pid)", "Copy PID \(entry.pid)")) { copyToPasteboard("\(entry.pid)") }
            Button(L("复制完整信息", "Copy Full Info")) {
                copyToPasteboard("\(entry.processName) (PID \(entry.pid)) · \(entry.transport.rawValue) :\(entry.port) · \(entry.addresses.joined(separator: ", "))")
            }
            if let path = entry.executablePath {
                Divider()
                Button(L("在访达中显示可执行文件", "Reveal Executable in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            Divider()
            Button(L("打开“活动监视器”", "Open Activity Monitor")) {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
    }

    @ViewBuilder
    private var processIcon: some View {
        if let icon = ProcessIconCache.icon(for: entry.pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.medium)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: entry.pid < 500 ? "gearshape.2.fill" : "terminal.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.12)))
        }
    }
}

/// Caches `NSRunningApplication` icon lookups per PID. Looking the application up on every
/// body evaluation made scrolling the port table noticeably slow.
@MainActor
private enum ProcessIconCache {
    private static var icons: [Int32: NSImage] = [:]
    private static var missing: Set<Int32> = []

    static func icon(for pid: Int32) -> NSImage? {
        if let cached = icons[pid] { return cached }
        if missing.contains(pid) { return nil }
        if let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon {
            icons[pid] = icon
            return icon
        }
        missing.insert(pid)
        return nil
    }
}
