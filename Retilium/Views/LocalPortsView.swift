import SwiftUI
import AppKit

struct LocalPortsView: View {
    @Environment(LocalPortsViewModel.self) private var model
    @State private var isInspectorPresented = false
    @AppStorage("settings.viewMode.ports") private var viewModeRaw = CollectionViewMode.list.rawValue
    @AppStorage("settings.ports.groupByProcess") private var groupByProcess = false

    private var viewModeBinding: Binding<CollectionViewMode> {
        Binding(
            get: { CollectionViewMode(rawValue: viewModeRaw) ?? .list },
            set: { viewModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        @Bindable var model = model
        return VStack(spacing: 0) {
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
                if let changes = model.changes, !changes.isEmpty {
                    portChangesBanner(changes)
                }
                filterBar
                tableCard
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 26)
            .frame(maxWidth: 1360, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .inspectorSidebar(isPresented: isInspectorPresented, onDismiss: closeInspector) {
            PortInspectorView()
                .environment(model)
        }
        .detailsSidebarToolbar(isPresented: isInspectorPresented) {
            toggleInspector()
        }
        .task {
            await model.loadIfNeeded()
            if ProcessInfo.processInfo.environment["RETILIUM_OPEN_FIRST_PORT"] == "1",
               model.selectedEntryID == nil,
               let first = model.visibleEntries.first {
                model.selectEntry(first.id)
            }
        }
        .onChange(of: model.selectedEntryID) { _, newValue in
            updateInspector(presented: newValue != nil)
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
        model.selectEntry(nil)
    }

    // MARK: Header

    private var header: some View {
        PageHeader(title: L("本机端口", "Local Ports"), subtitle: headerSubtitle, symbol: AppSection.ports.symbol) {
            HStack(spacing: 9) {
                ViewModeToggle(mode: viewModeBinding, tint: Theme.accent)
                    .disabled(groupByProcess)
                    .opacity(groupByProcess ? 0.4 : 1)
                    .help(groupByProcess ? L("按进程分组时固定为分组视图；关闭分组后可切换卡片 / 列表", "Grouped view is fixed while grouping by process; turn grouping off to use card / list view") : L("切换卡片 / 列表视图", "Switch between card and list view"))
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

            Toggle(L("按进程分组", "Group by Process"), isOn: $groupByProcess)
                .toggleStyle(.checkbox)
                .font(.system(size: 12, weight: .medium))
                .fixedSize()
                .help(L("将同一进程的多个监听 / 绑定端口合并显示（选择会记住）", "Merge the ports of each process into one card (remembered)"))

            Text(L("\(model.visibleEntries.count) 条", "\(model.visibleEntries.count) rows"))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 48, alignment: .trailing)
        }
    }

    // MARK: Port changes

    private func portChangesBanner(_ changes: PortChangeSummary) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.left.arrow.right.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("与上次刷新相比：新增 \(changes.added.count) 个 · 关闭 \(changes.removed.count) 个", "Since the previous refresh: \(changes.added.count) added · \(changes.removed.count) closed"))
                    .font(.system(size: 12.5, weight: .semibold))
                HStack(spacing: 6) {
                    if !changes.added.isEmpty {
                        changeList(symbol: "plus", label: L("新增", "Added"), entries: changes.added, tint: Theme.green)
                    }
                    if !changes.removed.isEmpty {
                        changeList(symbol: "minus", label: L("关闭", "Closed"), entries: changes.removed, tint: Theme.rose)
                    }
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 6)
            Button {
                model.changes = nil
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(L("忽略本次变化提示", "Dismiss this change summary"))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.blue.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.blue.opacity(0.18), lineWidth: 1))
    }

    private func changeList(symbol: String, label: String, entries: [LocalPortEntry], tint: Color) -> some View {
        let shown = entries.prefix(5).map { "\($0.transport.rawValue):\($0.port) \($0.processName)" }.joined(separator: L("、", ", "))
        let suffix = entries.count > 5 ? L(" 等 \(entries.count) 个", " +") : ""
        return HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            Text("\(label)：\(shown)\(suffix)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.10)))
    }

    // MARK: Table

    @ViewBuilder
    private var tableCard: some View {
        if groupByProcess {
            groupedPortsView
        } else if viewModeBinding.wrappedValue == .card {
            portCards
        } else {
            listTableCard
        }
    }

    // MARK: Grouped by process

    private var groupedPortsView: some View {
        Group {
            if model.visibleEntries.isEmpty {
                GlassCard(padding: 0, radius: 12) {
                    emptyTable
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 10) {
                        ForEach(model.groupedEntries) { group in
                            portGroupCard(group)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func portGroupCard(_ group: LocalPortGroup) -> some View {
        let first = group.entries.first
        let accent: Color = group.udpCount > 0 && group.tcpCount == 0 ? Theme.amber : Theme.accent
        return GlassCard(padding: 12, radius: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    groupIcon(pid: group.pid, tint: accent)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(group.processName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .lineLimit(1)
                            Text(verbatim: "PID \(group.pid)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        if let path = first?.executablePath {
                            Text(path)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(L("\(group.entries.count) 个端口", "\(group.entries.count) ports"))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                        Text("\(group.user) · TCP \(group.tcpCount) · UDP \(group.udpCount)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Divider().opacity(0.5)
                VStack(spacing: 0) {
                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                        groupPortRow(entry)
                        if index < group.entries.count - 1 {
                            Divider().opacity(0.35).padding(.leading, 78)
                        }
                    }
                }
            }
        }
    }

    private func groupPortRow(_ entry: LocalPortEntry) -> some View {
        let selected = model.selectedEntryID == entry.id
        let tint: Color = entry.transport == .tcp ? Theme.accent : Theme.amber
        return Button {
            model.selectEntry(entry.id)
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: "\(entry.port)")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                    .frame(width: 56, alignment: .leading)
                TagView(text: entry.transport.rawValue, color: tint)
                    .frame(width: 46, alignment: .leading)
                Text(entry.addresses.joined(separator: ", "))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.addresses.joined(separator: "\n"))
                if model.isNewEntry(entry) {
                    TagView(text: L("新增", "New"), color: Theme.green, icon: "plus")
                }
                Text(entry.service.isEmpty ? "—" : entry.service)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(entry.service.isEmpty ? Color.secondary.opacity(0.6) : Color.primary.opacity(0.82))
                    .lineLimit(1)
                    .frame(width: 126, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary.opacity(selected ? 0.9 : 0.4))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6.5)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.12))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func groupIcon(pid: Int32, tint: Color) -> some View {
        if let icon = ProcessIconCache.icon(for: pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 30, height: 30)
        } else {
            IconBubble(symbol: pid < 500 ? "gearshape.2.fill" : "terminal.fill", tint: tint, size: 30)
        }
    }

    private var portCards: some View {
        Group {
            if model.visibleEntries.isEmpty {
                GlassCard(padding: 0, radius: 12) {
                    emptyTable
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(model.visibleEntries) { entry in
                            PortCardView(entry: entry, isNew: model.isNewEntry(entry), isSelected: model.selectedEntryID == entry.id) {
                                model.selectEntry(entry.id)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var listTableCard: some View {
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
                                PortRowView(
                                    entry: entry,
                                    isAlternate: index % 2 == 1,
                                    isNew: model.isNewEntry(entry),
                                    isSelected: model.selectedEntryID == entry.id
                                ) {
                                    model.selectEntry(entry.id)
                                }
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

private struct PortCardView: View {
    let entry: LocalPortEntry
    var isNew: Bool = false
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var hovering = false

    private var tint: Color {
        entry.transport == .tcp ? Theme.accent : Theme.amber
    }

    var body: some View {
        Button(action: onSelect) {
            GlassCard(padding: 14, radius: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .center, spacing: 10) {
                        processIcon
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.processName)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            Text(entry.executablePath ?? L("无可执行文件路径", "No executable path"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary.opacity(0.85))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 6)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(verbatim: "\(entry.port)")
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundStyle(tint)
                            TagView(text: entry.transport.rawValue, color: tint, filled: hovering)
                            if isNew {
                                TagView(text: L("新增", "New"), color: Theme.green, icon: "plus")
                            }
                        }
                    }

                    Divider().opacity(0.55)

                    HStack(spacing: 6) {
                        if !entry.service.isEmpty {
                            TagView(text: entry.service, color: .secondary)
                        }
                        Spacer(minLength: 4)
                        Text("PID \(entry.pid)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("· \(entry.user)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        Image(systemName: "network")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.blue)
                        Text(entry.addressSummary)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 100, maxHeight: .infinity, alignment: .topLeading)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? tint.opacity(0.85) : Theme.accent.opacity(hovering ? 0.28 : 0), lineWidth: isSelected ? 1.5 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(entry.executablePath ?? entry.processName)
    }

    @ViewBuilder
    private var processIcon: some View {
        if let icon = ProcessIconCache.icon(for: entry.pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)
        } else {
            IconBubble(symbol: entry.pid < 500 ? "gearshape.2.fill" : "terminal.fill", tint: tint, size: 36)
        }
    }
}

private struct PortRowView: View {
    let entry: LocalPortEntry
    let isAlternate: Bool
    var isNew: Bool = false
    let isSelected: Bool
    let onSelect: () -> Void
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
                    HStack(spacing: 5) {
                        Text(entry.processName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        if isNew {
                            TagView(text: L("新增", "New"), color: Theme.green, icon: "plus")
                        }
                    }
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
        .background {
            if isSelected {
                tint.opacity(0.12)
            } else if hovering {
                Theme.accent.opacity(0.065)
            } else if isAlternate {
                Color.primary.opacity(0.018)
            } else {
                Color.clear
            }
        }
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(tint).frame(width: 2.5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onSelect)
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
enum ProcessIconCache {
    private static var icons: [Int32: NSImage] = [:]
    private static var missing: Set<Int32> = []
    /// Long sessions see many short-lived PIDs; drop the cache instead of growing without bound.
    private static let maxEntries = 128

    static func icon(for pid: Int32) -> NSImage? {
        if let cached = icons[pid] { return cached }
        if missing.contains(pid) { return nil }
        if let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon {
            if icons.count + missing.count >= maxEntries {
                icons.removeAll(keepingCapacity: true)
                missing.removeAll(keepingCapacity: true)
            }
            icons[pid] = icon
            return icon
        }
        if icons.count + missing.count >= maxEntries {
            icons.removeAll(keepingCapacity: true)
            missing.removeAll(keepingCapacity: true)
        }
        missing.insert(pid)
        return nil
    }

    static func removeAll() {
        icons.removeAll(keepingCapacity: true)
        missing.removeAll(keepingCapacity: true)
    }
}
