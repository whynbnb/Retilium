import SwiftUI

struct NetworkToolsView: View {
    @Environment(NetworkToolsViewModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(
                    title: L("网络工具", "Network Tools"),
                    subtitle: L("Ping、路由追踪、DNS 查询、远程端口连通性检测、子网计算与 iperf3 吞吐测试，全部在本机完成。", "Ping, traceroute, DNS lookups, remote TCP port checks, subnet calculation and iperf3 throughput tests, all performed locally."),
                    symbol: AppSection.tools.symbol
                ) {
                    EmptyView()
                }
                toolSelector
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.selectedTool {
                    case .ping:
                        pingTool
                    case .traceroute:
                        tracerouteTool
                    case .dns:
                        dnsTool
                    case .portCheck:
                        portProbeTool
                    case .subnet:
                        subnetTool
                    case .iperf3:
                        Iperf3ToolView()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: 1100, alignment: .leading)
            }
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["RETILIUM_SCROLL_BOTTOM"] == "1" ? .bottom : .top)
        }
        .pinnedToAvailableSize()
        .onAppear {
            // Optional development hook: `RETILIUM_TOOL=iperf3` (or another tool raw value) selects a tool.
            if let raw = ProcessInfo.processInfo.environment["RETILIUM_TOOL"], let tool = NetworkTool(rawValue: raw) {
                model.selectedTool = tool
            }
        }
    }

    // MARK: Tool selector

    private var toolSelector: some View {
        HStack(spacing: 4) {
            ForEach(NetworkTool.allCases) { tool in
                let selected = model.selectedTool == tool
                Button {
                    model.selectedTool = tool
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tool.symbol).font(.system(size: 11, weight: .semibold))
                        Text(tool.title).font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background {
                        if selected { Capsule().fill(Theme.accent) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
        .fixedSize()
    }

    // MARK: Ping

    private var pingTool: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            formCard(title: L("Ping 连通性测试", "Ping Connectivity Test"), symbol: "wave.3.right", tint: Theme.accent) {
                Text(L("向目标主机发送 ICMP Echo 请求，统计丢包率与往返延迟（最小 / 平均 / 最大 / 抖动）。", "Send ICMP echo requests to a host and measure packet loss plus round-trip latency (min / avg / max / stddev)."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 12) {
                    labeledField(L("主机名或 IP", "Hostname or IP")) {
                        toolTextField("192.168.31.1", text: $model.pingHost)
                            .onSubmit { model.runPing() }
                    }
                    .frame(maxWidth: 360)
                    labeledField(L("次数", "Count")) {
                        Picker(L("次数", "Count"), selection: $model.pingCount) {
                            ForEach([1, 4, 10], id: \.self) { count in
                                Text(verbatim: "\(count)").tag(count)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.runPing()
                    } label: {
                        Label(L("开始 Ping", "Run Ping"), systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .disabled(model.pingIsRunning || model.pingHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
                if model.pingIsRunning {
                    runningIndicator(L("正在 Ping…", "Pinging…"))
                }
            }

            if let error = model.pingError {
                ErrorBanner(message: error, tint: Theme.amber)
            }

            if let stats = model.pingStatistics {
                pingStatsCard(stats)
            }

            if !model.pingOutput.isEmpty {
                rawOutputCard(title: L("原始输出", "Raw Output"), output: model.pingOutput)
            }
        }
    }

    private func pingStatsCard(_ stats: PingStatistics) -> some View {
        let lossTint: Color = stats.packetLossPercent == 0 ? Theme.green : (stats.packetLossPercent >= 50 ? Theme.rose : Theme.amber)
        return GlassCard(padding: 16, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(L("统计结果", "Statistics")).font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                HStack(alignment: .top, spacing: 0) {
                    statBlock(
                        title: L("发送 / 接收", "Sent / Received"),
                        value: "\(stats.received) / \(stats.transmitted)",
                        detail: L("个数据包", "packets"),
                        tint: .primary
                    )
                    statDivider
                    statBlock(
                        title: L("丢包率", "Packet Loss"),
                        value: String(format: "%.1f%%", stats.packetLossPercent),
                        detail: stats.packetLossPercent == 0 ? L("全部收到响应", "All replies received") : L("存在未响应请求", "Some requests unanswered"),
                        tint: lossTint
                    )
                    statDivider
                    statBlock(
                        title: L("平均延迟", "Average RTT"),
                        value: stats.avgMS.map { String(format: "%.2f ms", $0) } ?? "—",
                        detail: L("往返时间", "round-trip time"),
                        tint: Theme.accent
                    )
                    statDivider
                    statBlock(
                        title: L("最小 / 最大", "Min / Max"),
                        value: stats.minMS != nil && stats.maxMS != nil
                            ? String(format: "%.2f / %.2f ms", stats.minMS ?? 0, stats.maxMS ?? 0)
                            : "—",
                        detail: stats.stddevMS.map { String(format: L("抖动 ±%.2f ms", "stddev ±%.2f ms"), $0) } ?? "—",
                        tint: Theme.blue
                    )
                }
            }
        }
    }

    // MARK: Traceroute

    private var tracerouteTool: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            formCard(title: L("路由追踪", "Traceroute"), symbol: "point.topleft.down.to.point.bottomright.curvepath", tint: Theme.blue) {
                Text(L("逐跳显示到目标主机的路径与每跳延迟。最多 16 跳，每跳探测一次，单跳等待 1 秒，因此全程通常不超过 20 秒。", "Show the hop-by-hop path to a host and the latency of each hop. Up to 16 hops, one probe per hop with a one-second wait, so a run usually finishes within 20 seconds."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 12) {
                    labeledField(L("主机名或 IP", "Hostname or IP")) {
                        toolTextField("example.com", text: $model.traceHost)
                            .onSubmit { model.runTraceroute() }
                    }
                    .frame(maxWidth: 360)
                    labeledField(L("最大跳数", "Max Hops")) {
                        Picker(L("最大跳数", "Max Hops"), selection: $model.traceMaxHops) {
                            ForEach([8, 16, 24], id: \.self) { hops in
                                Text(verbatim: "\(hops)").tag(hops)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.runTraceroute()
                    } label: {
                        Label(L("开始追踪", "Run Traceroute"), systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.blue, compact: true))
                    .disabled(model.traceIsRunning || model.traceHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if model.traceIsRunning {
                    runningIndicator(L("正在追踪路由，最多约 20 秒…", "Tracing route, up to about 20 seconds…"))
                }
            }

            if let error = model.traceError {
                ErrorBanner(message: error, tint: Theme.amber)
            }

            if !model.traceOutput.isEmpty {
                rawOutputCard(
                    title: model.traceElapsed.map { String(format: L("路由结果 · 耗时 %.1f 秒", "Route · %.1f s"), $0) } ?? L("路由结果", "Route"),
                    output: model.traceOutput
                )
            }
        }
    }

    // MARK: DNS

    private var dnsTool: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            formCard(title: L("DNS 查询", "DNS Lookup"), symbol: "magnifyingglass.circle", tint: Theme.violet) {
                Text(L("通过系统解析器或指定 DNS 服务器查询记录。选择 PTR 并输入 IP 地址时会自动执行反向解析。", "Query records through the system resolver or a custom DNS server. Choose PTR with an IP address for a reverse lookup."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 12) {
                    labeledField(L("域名或 IP", "Domain or IP")) {
                        toolTextField("example.com", text: $model.dnsName)
                            .onSubmit { model.runDNSLookup() }
                    }
                    .frame(maxWidth: 300)
                    labeledField(L("记录类型", "Record Type")) {
                        Picker(L("记录类型", "Record Type"), selection: $model.dnsType) {
                            ForEach(DNSRecordType.allCases) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 96)
                    }
                    labeledField(L("DNS 服务器（可选）", "DNS Server (optional)")) {
                        toolTextField(L("留空使用系统默认", "Blank = system default"), text: $model.dnsServer)
                            .onSubmit { model.runDNSLookup() }
                    }
                    .frame(maxWidth: 240)
                    Spacer(minLength: 0)
                    Button {
                        model.runDNSLookup()
                    } label: {
                        Label(L("查询", "Look Up"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.violet, compact: true))
                    .disabled(model.dnsIsRunning || model.dnsName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if model.dnsIsRunning {
                    runningIndicator(L("正在查询 DNS…", "Looking up DNS…"))
                }
            }

            if let error = model.dnsError {
                ErrorBanner(message: error, tint: Theme.amber)
            }

            if !model.dnsAnswers.isEmpty {
                GlassCard(padding: 14, radius: 12) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 7) {
                            Image(systemName: "list.bullet.rectangle").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.violet)
                            Text(L("查询结果", "Answers")).font(.system(size: 13, weight: .semibold))
                            Text("\(model.dnsAnswers.count)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                            if let type = model.dnsResolvedType {
                                TagView(text: type.rawValue, color: Theme.violet)
                            }
                            if let elapsed = model.dnsElapsedMS {
                                Text(String(format: "%.0f ms", elapsed))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                copyToPasteboard(model.dnsAnswers.joined(separator: "\n"))
                            } label: {
                                Label(L("复制全部", "Copy All"), systemImage: "doc.on.doc")
                            }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                        }
                        ForEach(Array(model.dnsAnswers.enumerated()), id: \.offset) { index, answer in
                            if index > 0 { Divider().opacity(0.5) }
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: "\(index + 1).")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)
                                Text(answer)
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Button {
                                    copyToPasteboard(answer)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(L("复制此记录", "Copy this record"))
                            }
                        }
                    }
                }
            } else if model.dnsHasRun, model.dnsError == nil {
                GlassCard {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: L("未找到 DNS 记录", "No DNS Records Found"),
                        message: L("该域名没有所选的记录类型，或所指定的 DNS 服务器未返回结果。", "The name has no records of the selected type, or the DNS server returned no result.")
                    )
                }
            }
        }
    }

    // MARK: Remote port probe

    private var portProbeTool: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            formCard(title: L("远程 TCP 端口检测", "Remote TCP Port Check"), symbol: "cable.connector", tint: Theme.amber) {
                Text(L("尝试与远程主机的指定 TCP 端口建立连接（超时 3 秒），用于判断端口是否开放以及大致握手延迟。", "Attempt a TCP connection to a port on a remote host (3-second timeout) to see whether it is open and estimate handshake latency."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 12) {
                    labeledField(L("主机名或 IP", "Hostname or IP")) {
                        toolTextField("example.com", text: $model.probeHost)
                            .onSubmit { model.runPortProbe() }
                    }
                    .frame(maxWidth: 340)
                    labeledField(L("端口", "Port")) {
                        toolTextField("443", text: $model.probePort)
                            .onSubmit { model.runPortProbe() }
                    }
                    .frame(width: 90)
                    Spacer(minLength: 0)
                    Button {
                        model.runPortProbe()
                    } label: {
                        Label(L("检测端口", "Check Port"), systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.amber, compact: true))
                    .disabled(model.probeIsRunning || model.probeHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.probePort.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if model.probeIsRunning {
                    runningIndicator(L("正在检测端口连通性…", "Checking port connectivity…"))
                }
            }

            if let error = model.probeError {
                ErrorBanner(message: error, tint: Theme.amber)
            }

            if let status = model.probeStatus {
                let target = "\(model.probeLastTarget ?? model.probeHost):\(model.probeLastPort.map(String.init) ?? model.probePort)"
                let reachable = isReachable(status)
                let latency = probeLatency(status)
                let tint = reachable ? Theme.green : Theme.rose
                HStack(alignment: .center, spacing: 12) {
                    IconBubble(symbol: reachable ? "checkmark.circle.fill" : "xmark.circle.fill", tint: tint, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reachable ? L("端口开放，可建立 TCP 连接", "Port Is Open and Accepts TCP Connections") : L("无法连接到该端口", "Unable to Connect to This Port"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(reachable
                             ? L("\(target) 握手成功 · 耗时 \(String(format: "%.1f", latency ?? 0)) ms", "\(target) handshake succeeded · \(String(format: "%.1f", latency ?? 0)) ms")
                             : L("\(target) 拒绝连接、超时或被防火墙过滤（耗时 \(String(format: "%.0f", model.probeElapsedMS ?? 0)) ms）。", "\(target) refused the connection, timed out or was filtered by a firewall (\(String(format: "%.0f", model.probeElapsedMS ?? 0)) ms)."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.09)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.20), lineWidth: 1))
            }
        }
    }

    // MARK: Subnet calculator

    private var subnetTool: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            formCard(title: L("IPv4 子网计算器", "IPv4 Subnet Calculator"), symbol: "square.grid.3x3", tint: Theme.green) {
                Text(L("输入 CIDR（如 192.168.31.83/24）或 IP + 子网掩码（如 192.168.31.83/255.255.255.0），结果会随输入实时更新。", "Enter CIDR (e.g. 192.168.31.83/24) or an IP with a dotted netmask (e.g. 192.168.31.83/255.255.255.0); results update as you type."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 12) {
                    labeledField(L("IP 地址 / 前缀或掩码", "IP Address / Prefix or Netmask")) {
                        toolTextField("192.168.31.83/24", text: $model.subnetInput)
                            .onSubmit { copyToPasteboard(model.subnetResult?.cidr ?? model.subnetInput) }
                    }
                    .frame(maxWidth: 360)
                    Spacer(minLength: 0)
                }
                let trimmed = model.subnetInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, model.subnetResult == nil {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10.5)).foregroundStyle(Theme.amber)
                        Text(L("无法解析：请输入合法的 IPv4 地址与 0–32 的前缀，或连续的子网掩码（例如 192.168.31.83/24）。", "Unable to parse: enter a valid IPv4 address with a 0–32 prefix or a contiguous netmask (e.g. 192.168.31.83/24)."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let result = model.subnetResult {
                GlassCard(padding: 16, radius: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 7) {
                            Image(systemName: "square.grid.3x3").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.green)
                            Text(L("子网详情", "Subnet Details")).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            TagView(text: "/\(result.prefixLength)", color: Theme.green)
                            TagView(text: result.scope, color: .secondary)
                        }
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 8) {
                                InfoRow(label: L("输入地址", "Address"), value: result.ip, mono: true, copyable: true)
                                InfoRow(label: L("网络地址", "Network"), value: result.cidr, mono: true, valueColor: Theme.accent, copyable: true)
                                InfoRow(label: L("子网掩码", "Netmask"), value: result.netmask, mono: true, copyable: true)
                                InfoRow(label: L("通配符掩码", "Wildcard"), value: result.wildcard, mono: true, copyable: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(spacing: 8) {
                                InfoRow(label: L("广播地址", "Broadcast"), value: result.broadcast, mono: true, copyable: true)
                                InfoRow(label: L("可用主机范围", "Usable Range"), value: result.usableRange, mono: true, copyable: true)
                                InfoRow(label: L("总地址数", "Total Addresses"), value: "\(result.totalAddresses)", mono: true)
                                InfoRow(label: L("可用主机数", "Usable Hosts"), value: "\(result.usableHosts)", mono: true, valueColor: Theme.green)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    // MARK: Shared building blocks

    private func isReachable(_ status: PortProbeState) -> Bool {
        if case .reachable = status { return true }
        return false
    }

    private func probeLatency(_ status: PortProbeState) -> Double? {
        if case .reachable(let latency) = status { return latency }
        return nil
    }

    private func formCard<Content: View>(
        title: String,
        symbol: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        GlassCard(padding: 16, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(tint)
                    Text(title).font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                }
                content()
            }
        }
    }

    private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func toolTextField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }

    private func runningIndicator(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func rawOutputCard(title: String, output: String) -> some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: "terminal").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        copyToPasteboard(output)
                    } label: {
                        Label(L("复制输出", "Copy Output"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                }
                ScrollView(.vertical) {
                    Text(output)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                }
                .frame(maxHeight: 280)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
            }
        }
    }

    private func statBlock(title: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1, height: 40).padding(.horizontal, 12)
    }
}
