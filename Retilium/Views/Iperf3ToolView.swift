import SwiftUI
import AppKit

/// iperf3 client/server tool. The executable is never bundled: it is resolved from Settings
/// (custom path → env var → PATH/common folders) and launched as a foreground child process.
struct Iperf3ToolView: View {
    @Environment(Iperf3ViewModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var showClientAdvanced = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_ADVANCED"] == "1"
    @State private var showServerAdvanced = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_ADVANCED"] == "1"
    @State private var showClientExpert = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_EXPERT"] == "1"
    @State private var showServerExpert = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_EXPERT"] == "1"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            binaryCard
            modeCard
            presetCard
            if model.mode == .client {
                clientMainCard
                clientAdvancedCard
            } else {
                serverMainCard
                serverAdvancedCard
            }
            if let error = model.errorMessage {
                ErrorBanner(message: error, onDismiss: { model.errorMessage = nil }, tint: Theme.amber)
            }
            if let summary = model.summary {
                summaryCard(summary)
            }
            if !model.output.isEmpty || model.isRunning {
                outputCard
            }
        }
        .task(id: "\(settings.iperf3CustomPath)\u{1F}\(settings.iperf3EnvironmentVariable)") {
            await model.refreshBinary(
                customPath: settings.iperf3CustomPath,
                environmentVariable: settings.iperf3EnvironmentVariable
            )
            applyDevelopmentPresetIfRequested()
            runDevelopmentDemoIfRequested()
        }
        .onChange(of: model.client.proto) { _, newValue in
            // -F is rejected by iperf3 in UDP mode; clear a stale TCP file selection.
            if newValue == .udp {
                model.client.filePath = ""
            }
        }
        .onChange(of: model.client) { _, _ in
            model.clientPresetDidChange()
        }
        .onChange(of: model.server) { _, _ in
            model.serverPresetDidChange()
        }
    }

    /// Optional automation hook: `RETILIUM_IPERF3_PRESET=tcpDownload|udpQuality|...` selects a scenario.
    private func applyDevelopmentPresetIfRequested() {
        guard let raw = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_PRESET"] else { return }
        switch model.mode {
        case .client:
            if let preset = Iperf3ClientPreset(rawValue: raw), model.selectedClientPreset == nil {
                model.applyClientPreset(preset)
            }
        case .server:
            if let preset = Iperf3ServerPreset(rawValue: raw), model.selectedServerPreset == nil {
                model.applyServerPreset(preset)
            }
        }
    }

    /// Optional automation hook: `RETILIUM_IPERF3_DEMO=server|client` starts a run for screenshots/UI checks.
    private func runDevelopmentDemoIfRequested() {
        guard let demo = ProcessInfo.processInfo.environment["RETILIUM_IPERF3_DEMO"], !model.isRunning, model.output.isEmpty else {
            return
        }
        let env = ProcessInfo.processInfo.environment
        switch demo {
        case "server":
            model.mode = .server
            if let port = env["RETILIUM_IPERF3_PORT"] { model.server.port = port }
            model.server.oneOff = env["RETILIUM_IPERF3_ONE_OFF"] == "1"
            model.startServer(
                customPath: settings.iperf3CustomPath,
                environmentVariable: settings.iperf3EnvironmentVariable
            )
        case "client":
            model.mode = .client
            if let host = env["RETILIUM_IPERF3_HOST"] { model.client.host = host }
            if let port = env["RETILIUM_IPERF3_PORT"] { model.client.port = port }
            if let seconds = env["RETILIUM_IPERF3_TIME"] { model.client.timeSeconds = seconds }
            if let parallel = env["RETILIUM_IPERF3_PARALLEL"] { model.client.parallel = parallel }
            model.startClient(
                customPath: settings.iperf3CustomPath,
                environmentVariable: settings.iperf3EnvironmentVariable
            )
        default:
            break
        }
    }

    // MARK: Binary status

    private var binaryCard: some View {
        GlassCard(padding: 14, radius: 12) {
            HStack(alignment: .center, spacing: 12) {
                IconBubble(
                    symbol: model.binary?.isAvailable == true ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                    tint: model.binary?.isAvailable == true ? Theme.green : Theme.amber,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("iperf3").font(.system(size: 13.5, weight: .semibold))
                        if let info = model.binary {
                            TagView(
                                text: info.isAvailable ? L("已就绪", "Ready") : L("未找到", "Not Found"),
                                color: info.isAvailable ? Theme.green : Theme.amber
                            )
                            if let version = info.version {
                                TagView(text: "v\(version)", color: Theme.accent)
                            }
                            if info.isLoadingVersion {
                                ProgressView().controlSize(.mini)
                            }
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                        Spacer(minLength: 0)
                    }
                    binaryDetail
                }
                SettingsLink {
                    Label(L("设置…", "Settings…"), systemImage: "gearshape")
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .help(L("在设置中配置 iperf3 环境变量或可执行文件路径", "Configure the iperf3 environment variable or executable path in Settings"))
            }
        }
    }

    @ViewBuilder
    private var binaryDetail: some View {
        if let info = model.binary {
            if let path = info.resolution.path {
                Text(path)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(info.resolution.sourceLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text(info.resolution.localizedFailure ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L(
                    "Retilium 不内置也不下载 iperf3 二进制，请自行安装后通过环境变量或自定义路径提供。",
                    "Retilium does not bundle or download iperf3; install it yourself and provide it through an environment variable or custom path."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(L("正在检测 iperf3 可执行文件…", "Looking for the iperf3 executable…"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Mode

    private var modeCard: some View {
        @Bindable var model = model
        let isClient = model.mode == .client
        return GlassCard(padding: 14, radius: 12) {
            HStack(spacing: 12) {
                IconBubble(
                    symbol: isClient ? "arrow.up.right.circle.fill" : "server.rack",
                    tint: isClient ? Theme.accent : Theme.blue,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(isClient ? L("客户端测速", "Client Test") : L("服务端模式", "Server Mode"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(isClient
                         ? L("连接远端 iperf3 服务端，测量上行、下行或双向吞吐量。", "Connect to an iperf3 server and measure forward, reverse or bidirectional throughput.")
                         : L("在本机启动 iperf3 服务端，等待其他设备连接测速。", "Run an iperf3 server on this Mac and wait for clients to connect."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Picker(L("模式", "Mode"), selection: $model.mode) {
                    ForEach(Iperf3Mode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 196)
                .disabled(model.isRunning)
            }
        }
    }

    // MARK: Presets

    private var presetCard: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.violet)
                    Text(L("典型用法", "Typical Scenarios"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer(minLength: 8)
                    Button {
                        if model.mode == .client {
                            model.resetClientOptions()
                        } else {
                            model.resetServerOptions()
                        }
                    } label: {
                        Label(L("恢复默认", "Reset"), systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .disabled(model.isRunning)
                    .help(L(
                        "恢复默认基础参数（保留地址、端口、绑定与认证设置）",
                        "Restore default basic options (keeps host, port, bind and authentication settings)"
                    ))
                }

                if model.mode == .client {
                    FlowLayout(spacing: 8) {
                        ForEach(Iperf3ClientPreset.allCases) { preset in
                            presetChip(
                                preset.title,
                                symbol: preset.symbol,
                                selected: model.selectedClientPreset == preset,
                                tint: Theme.accent
                            ) {
                                model.applyClientPreset(preset)
                            }
                            .disabled(model.isRunning)
                        }
                    }
                    presetFootnote(
                        selectedTitle: model.selectedClientPreset?.title,
                        selectedSummary: model.selectedClientPreset?.summary,
                        emptyText: L(
                            "选择一种典型用法，自动填入基础参数并勾选对应高级选项。",
                            "Pick a scenario to fill the basic fields and check the matching advanced options."
                        )
                    )
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(Iperf3ServerPreset.allCases) { preset in
                            presetChip(
                                preset.title,
                                symbol: preset.symbol,
                                selected: model.selectedServerPreset == preset,
                                tint: Theme.blue
                            ) {
                                model.applyServerPreset(preset)
                            }
                            .disabled(model.isRunning)
                        }
                    }
                    presetFootnote(
                        selectedTitle: model.selectedServerPreset?.title,
                        selectedSummary: model.selectedServerPreset?.summary,
                        emptyText: L(
                            "选择一种服务端典型用法，自动填入端口行为与限制参数。",
                            "Pick a server scenario to fill its connection behavior and limits."
                        )
                    )
                }
            }
        }
    }

    private func presetChip(
        _ title: String,
        symbol: String,
        selected: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                Capsule().fill(selected ? tint : Color.primary.opacity(0.055))
            }
            .overlay {
                Capsule().strokeBorder(selected ? Color.clear : Color.primary.opacity(0.08), lineWidth: 0.8)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func presetFootnote(selectedTitle: String?, selectedSummary: String?, emptyText: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: selectedSummary == nil ? "info.circle" : "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selectedSummary == nil ? Color.secondary : Theme.green)
                .padding(.top, 1)
            if let selectedTitle, let selectedSummary {
                Text(L("已自动设置「\(selectedTitle)」：\(selectedSummary)", "Auto-configured “\(selectedTitle)”: \(selectedSummary)"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(emptyText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Client form

    private var clientMainCard: some View {
        @Bindable var model = model
        let running = model.isRunning
        let available = model.binary?.isAvailable == true
        return GlassCard(padding: 16, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(L("客户端测试", "Client Test"), symbol: "arrow.up.right.circle", tint: Theme.accent) {
                    if running {
                        runningBadge
                    }
                    if running {
                        Button {
                            model.stop()
                        } label: {
                            Label(model.isStopping ? L("正在停止…", "Stopping…") : L("停止", "Stop"), systemImage: "stop.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.rose, compact: true))
                        .disabled(model.isStopping)
                    } else {
                        Button {
                            model.startClient(
                                customPath: settings.iperf3CustomPath,
                                environmentVariable: settings.iperf3EnvironmentVariable
                            )
                        } label: {
                            Label(L("开始测速", "Start Test"), systemImage: "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(compact: true))
                        .disabled(!available)
                        .keyboardShortcut(.defaultAction)
                    }
                }

                if running, let started = model.startedAt {
                    runningRow(text: L("正在进行 iperf3 测试…", "Running iperf3 test…"), startedAt: started)
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .bottom, spacing: 12) {
                        labeledField(L("服务器地址", "Server Address")) {
                            monoField(L("192.168.31.1 或 example.com", "192.168.31.1 or example.com"), text: $model.client.host)
                        }
                        .frame(maxWidth: 360)

                        labeledField(L("端口", "Port")) {
                            monoField("5201", text: $model.client.port)
                        }
                        .frame(width: 84)

                        labeledField(L("协议", "Protocol")) {
                            Picker(L("协议", "Protocol"), selection: $model.client.proto) {
                                ForEach(Iperf3Protocol.allCases) { proto in
                                    Text(proto.title).tag(proto)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 118)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .bottom, spacing: 12) {
                        labeledField(L("方向", "Direction")) {
                            Picker(L("方向", "Direction"), selection: $model.client.direction) {
                                ForEach(Iperf3Direction.allCases) { direction in
                                    Text(direction.title).tag(direction)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 246)
                        }

                        clientStopField

                        labeledField(L("并行流数", "Parallel Streams")) {
                            monoField("1", text: $model.client.parallel)
                        }
                        .frame(width: 78)

                        labeledField(L("目标带宽", "Target Bitrate")) {
                            monoField(L("可选，如 100M", "Optional, e.g. 100M"), text: $model.client.bitrate)
                        }
                        .frame(width: 156)
                        Spacer(minLength: 0)
                    }

                    if model.client.proto == .udp {
                        Text(L(
                            "UDP 模式：目标带宽留空时 iperf3 默认使用 1 Mbit/s；进行 UDP 测速时建议显式填写（如 100M 或 1G）。",
                            "UDP mode: a blank target bitrate makes iperf3 use 1 Mbit/s; set one explicitly for UDP tests (e.g. 100M or 1G)."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(running)
            }
        }
    }

    @ViewBuilder
    private var clientStopField: some View {
        @Bindable var model = model
        switch model.client.stopCondition {
        case .time:
            HStack(alignment: .bottom, spacing: 6) {
                labeledField(L("停止条件", "Stop Condition")) {
                    Picker(L("停止条件", "Stop Condition"), selection: $model.client.stopCondition) {
                        ForEach(Iperf3StopCondition.allCases) { condition in
                            Text(condition.title).tag(condition)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 108)
                }
                labeledField(L("持续时间", "Duration")) {
                    monoField("10", text: $model.client.timeSeconds)
                }
                .frame(width: 64)
                Text(L("秒", "s"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
        case .bytes, .blocks:
            HStack(alignment: .bottom, spacing: 6) {
                labeledField(L("停止条件", "Stop Condition")) {
                    Picker(L("停止条件", "Stop Condition"), selection: $model.client.stopCondition) {
                        ForEach(Iperf3StopCondition.allCases) { condition in
                            Text(condition.title).tag(condition)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 108)
                }
                if model.client.stopCondition == .bytes {
                    labeledField(L("传输字节数", "Bytes")) {
                        monoField("例如 100M", text: $model.client.byteCount)
                    }
                    .frame(width: 110)
                } else {
                    labeledField(L("数据块数", "Blocks")) {
                        monoField("例如 1000", text: $model.client.blockCount)
                    }
                    .frame(width: 110)
                }
            }
        }
    }

    private var clientAdvancedCard: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                disclosureHeader(
                    L("客户端高级参数", "Client Advanced Options"),
                    symbol: "slider.horizontal.3",
                    tint: Theme.violet,
                    isExpanded: $showClientAdvanced
                )
                if showClientAdvanced {
                    Divider().opacity(0.6)
                    clientAdvancedContent
                        .disabled(model.isRunning)
                }
            }
        }
    }

    private var clientAdvancedContent: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            advancedSectionTitle(L("报告与常用选项", "Reporting & Common Options"))
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("报告格式 -f", "Report Format -f")) {
                    Picker(L("报告格式", "Report Format"), selection: $model.client.reportFormat) {
                        ForEach(Iperf3ReportFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 190)
                }
                unitField(L("报告间隔 -i", "Report Interval -i"), placeholder: "1", text: $model.client.reportInterval, unit: L("秒", "s"), width: 72)
                unitField(L("省略前 N 秒 -O", "Omit Seconds -O"), placeholder: "0", text: $model.client.omitSeconds, unit: L("秒", "s"), width: 72)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("IP 版本", "IP Version")) {
                    Picker(L("IP 版本", "IP Version"), selection: $model.client.ipVersion) {
                        ForEach(Iperf3IPVersion.allCases) { version in
                            Text(version.title).tag(version)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 178)
                }
                labeledField(L("绑定地址 -B", "Bind Address -B")) {
                    monoField(L("可选，如 192.168.31.83%en0", "Optional, e.g. 192.168.31.83%en0"), text: $model.client.bindAddress)
                }
                .frame(maxWidth: 280)
                unitField(L("绑定网卡 --bind-dev", "Bind Device --bind-dev"), placeholder: "en0", text: $model.client.bindDevice, unit: nil, width: 96)
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                optionToggle(L("详细输出 -V", "Verbose -V"), isOn: $model.client.verbose)
                optionToggle(L("时间戳 --timestamps", "Timestamps --timestamps"), isOn: $model.client.timestamps)
                optionToggle(L("获取服务端输出 --get-server-output", "Get Server Output --get-server-output"), isOn: $model.client.getServerOutput)
                Spacer(minLength: 0)
            }
            if model.client.timestamps {
                HStack(alignment: .bottom, spacing: 10) {
                    labeledField(L("时间戳格式（strftime，留空用默认）", "Timestamp Format (strftime, blank = default)")) {
                        monoField("例如 %H:%M:%S", text: $model.client.timestampFormat)
                    }
                    .frame(width: 240)
                    Text(L("会加在每行输出前，解析仍会自动识别。", "Prepended to each output line; parsing still recognizes results."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                    Spacer(minLength: 0)
                }
            }

            expertDisclosure(
                L("网络微调、文件与认证（专家选项）", "Network Tuning, File & Authentication (Expert Options)"),
                isExpanded: $showClientExpert
            )
            if showClientExpert {
                Divider().opacity(0.5)
                clientExpertContent
            }
        }
    }

    private var clientExpertContent: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            advancedSectionTitle(L("网络与协议微调", "Network & Protocol Tuning"))
            HStack(alignment: .bottom, spacing: 12) {
                unitField(L("缓冲区长度 -l", "Buffer Length -l"), placeholder: "128K", text: $model.client.length, unit: nil, width: 86)
                unitField(L("套接字缓冲区 -w", "Socket Buffer -w"), placeholder: "256K", text: $model.client.windowSize, unit: nil, width: 86)
                unitField(L("客户端端口 --cport", "Client Port --cport"), placeholder: L("可选", "Opt."), text: $model.client.clientPort, unit: nil, width: 76)
                unitField(L("TOS -S", "TOS -S"), placeholder: "0–255", text: $model.client.tos, unit: nil, width: 80)
                unitField("DSCP", placeholder: "ef / 46", text: $model.client.dscp, unit: nil, width: 90)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                unitField(L("连接超时 --connect-timeout", "Connect Timeout --connect-timeout"), placeholder: "300", text: $model.client.connectTimeout, unit: "ms", width: 84)
                unitField(L("接收超时 --rcv-timeout", "Receive Timeout --rcv-timeout"), placeholder: "120000", text: $model.client.rcvTimeout, unit: "ms", width: 90)
                unitField(L("Pacing 定时器（已弃用）", "Pacing Timer (deprecated)"), placeholder: "1000", text: $model.client.pacingTimer, unit: "µs", width: 80)
                labeledField(L("调试输出 -d / --debug", "Debug Output -d / --debug")) {
                    Picker(L("调试输出", "Debug Output"), selection: $model.client.debugLevel) {
                        ForEach(Iperf3DebugLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                if model.client.proto == .tcp {
                    unitField(L("MSS -M", "MSS -M"), placeholder: "1460", text: $model.client.mss, unit: nil, width: 70)
                    optionToggle("TCP_NODELAY -N", isOn: $model.client.noDelay)
                        .padding(.bottom, 7)
                    optionToggle(L("零拷贝 -Z", "Zero-Copy -Z"), isOn: $model.client.zerocopy)
                        .padding(.bottom, 7)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                optionToggle(L("不分片 --dont-fragment", "Don't Fragment --dont-fragment"), isOn: $model.client.dontFragment)
                if model.client.proto == .udp {
                    optionToggle(L("64 位 UDP 计数器 --udp-counters-64bit", "64-bit UDP Counters --udp-counters-64bit"), isOn: $model.client.udpCounters64)
                    optionToggle(L("重复负载 --repeating-payload", "Repeating Payload --repeating-payload"), isOn: $model.client.repeatingPayload)
                    optionToggle(L("跳过接收复制 --skip-rx-copy", "Skip RX Copy --skip-rx-copy"), isOn: $model.client.skipRxCopy)
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("测试标题 -T", "Title -T")) {
                    monoField(L("可选，输出行前缀", "Optional line prefix"), text: $model.client.title)
                }
                .frame(width: 220)
                labeledField(L("附加数据 --extra-data", "Extra Data --extra-data")) {
                    monoField(L("可选，写入 JSON 结果", "Optional, stored in JSON results"), text: $model.client.extraData)
                }
                .frame(width: 260)
                Spacer(minLength: 0)
            }

            Divider().opacity(0.5)
            advancedSectionTitle(L("文件与认证", "File & Authentication"))
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("文件 -F（客户端发送的文件，UDP 不可用）", "File -F (sent by client; unavailable with UDP)")) {
                    pathField(
                        L("可选，文件路径", "Optional file path"),
                        text: $model.client.filePath,
                        disabled: model.client.proto == .udp,
                        chooseTitle: L("选择要发送的文件", "Choose File to Send"),
                        choose: {
                            if let path = chooseExistingFile(title: L("选择要发送的文件", "Choose File to Send")) {
                                model.client.filePath = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 330)
                labeledField(L("PID 文件 -I（可选）", "PID File -I (optional)")) {
                    pathField(
                        L("可选，写入进程 PID", "Optional process PID file"),
                        text: $model.client.pidFile,
                        disabled: false,
                        chooseTitle: L("选择 PID 文件保存位置", "Choose PID File Destination"),
                        choose: {
                            if let path = chooseSaveFile(
                                title: L("选择 PID 文件保存位置", "Choose PID File Destination"),
                                defaultName: "iperf3-client.pid"
                            ) {
                                model.client.pidFile = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 280)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("用户名 --username", "Username --username")) {
                    monoField(L("可选，认证用户名", "Optional auth username"), text: $model.client.username)
                }
                .frame(width: 170)
                labeledField(L("密码（IPERF3_PASSWORD）", "Password (IPERF3_PASSWORD)")) {
                    secureField(L("可选，认证密码", "Optional auth password"), text: $model.client.password)
                }
                .frame(width: 180)
                labeledField(L("RSA 公钥 --rsa-public-key-path", "RSA Public Key --rsa-public-key-path")) {
                    pathField(
                        L("可选，服务端公钥文件", "Optional server public key"),
                        text: $model.client.rsaPublicKeyPath,
                        disabled: false,
                        chooseTitle: L("选择 RSA 公钥", "Choose RSA Public Key"),
                        choose: {
                            if let path = chooseExistingFile(title: L("选择 RSA 公钥", "Choose RSA Public Key")) {
                                model.client.rsaPublicKeyPath = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 300)
                Spacer(minLength: 0)
            }
            Text(L(
                "认证信息不会出现在命令行中：密码通过 IPERF3_PASSWORD 环境变量传给子进程，仅保存在当前会话。",
                "Credentials never appear in the command line: the password is passed to iperf3 through the IPERF3_PASSWORD environment variable and kept only for this session."
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Server form

    private var serverMainCard: some View {
        @Bindable var model = model
        let running = model.isRunning
        let available = model.binary?.isAvailable == true
        return GlassCard(padding: 16, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(L("服务端", "Server"), symbol: "server.rack", tint: Theme.blue) {
                    if running {
                        runningBadge
                    }
                    if running {
                        Button {
                            model.stop()
                        } label: {
                            Label(model.isStopping ? L("正在停止…", "Stopping…") : L("停止服务端", "Stop Server"), systemImage: "stop.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.rose, compact: true))
                        .disabled(model.isStopping)
                    } else {
                        Button {
                            model.startServer(
                                customPath: settings.iperf3CustomPath,
                                environmentVariable: settings.iperf3EnvironmentVariable
                            )
                        } label: {
                            Label(L("启动服务端", "Start Server"), systemImage: "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.blue, compact: true))
                        .disabled(!available)
                    }
                }

                if running, let started = model.startedAt {
                    runningRow(text: serverRunningText, startedAt: started)
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .bottom, spacing: 12) {
                        labeledField(L("端口", "Port")) {
                            monoField("5201", text: $model.server.port)
                        }
                        .frame(width: 84)
                        labeledField(L("绑定地址 -B（可选）", "Bind Address -B (optional)")) {
                            monoField(L("留空监听所有地址", "Blank = all addresses"), text: $model.server.bindAddress)
                        }
                        .frame(maxWidth: 270)
                        labeledField(L("绑定网卡（可选）", "Bind Device (optional)")) {
                            monoField(L("如 en0", "e.g. en0"), text: $model.server.bindDevice)
                        }
                        .frame(width: 132)
                        labeledField(L("IP 版本", "IP Version")) {
                            Picker(L("IP 版本", "IP Version"), selection: $model.server.ipVersion) {
                                ForEach(Iperf3IPVersion.allCases) { version in
                                    Text(version.title).tag(version)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 178)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 16) {
                        optionToggle(L("处理一次连接后退出 -1", "Exit after one client (-1)"), isOn: $model.server.oneOff)
                        Spacer(minLength: 0)
                    }
                    Text(L(
                        "服务端由 Retilium 在前台托管，退出应用时会自动终止；客户端可使用任意 iperf3（含手机或另一台电脑）连接本机 IP 与端口。",
                        "The server runs in the foreground under Retilium and is terminated when the app quits; any iperf3 client (including a phone or another computer) can connect to this Mac's IP and port."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(running)
            }
        }
    }

    private var serverRunningText: String {
        if model.isStopping {
            return L("正在停止服务端…", "Stopping server…")
        }
        let port = model.activePort.map(String.init) ?? model.server.port
        if let test = model.latestTestNumber {
            return L("正在监听端口 \(port) · 测试 #\(test)", "Listening on port \(port) · test #\(test)")
        }
        return L("正在监听端口 \(port)，等待客户端连接…", "Listening on port \(port), waiting for a client…")
    }

    private var serverAdvancedCard: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                disclosureHeader(
                    L("服务端高级参数", "Server Advanced Options"),
                    symbol: "slider.horizontal.3",
                    tint: Theme.violet,
                    isExpanded: $showServerAdvanced
                )
                if showServerAdvanced {
                    Divider().opacity(0.6)
                    serverAdvancedContent
                        .disabled(model.isRunning)
                }
            }
        }
    }

    private var serverAdvancedContent: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            advancedSectionTitle(L("报告与限制", "Reporting & Limits"))
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("报告格式 -f", "Report Format -f")) {
                    Picker(L("报告格式", "Report Format"), selection: $model.server.reportFormat) {
                        ForEach(Iperf3ReportFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 190)
                }
                unitField(L("报告间隔 -i", "Report Interval -i"), placeholder: "1", text: $model.server.reportInterval, unit: L("秒", "s"), width: 72)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("服务端带宽上限 --server-bitrate-limit", "Server Bitrate Limit --server-bitrate-limit")) {
                    monoField(L("如 100M 或 100M/5", "e.g. 100M or 100M/5"), text: $model.server.serverBitrateLimit)
                }
                .frame(width: 200)
                unitField(L("空闲超时 --idle-timeout", "Idle Timeout --idle-timeout"), placeholder: L("无", "None"), text: $model.server.idleTimeout, unit: L("秒", "s"), width: 84)
                unitField(L("最大测试时长 --server-max-duration", "Max Test Duration --server-max-duration"), placeholder: L("无", "None"), text: $model.server.serverMaxDuration, unit: L("秒", "s"), width: 84)
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                optionToggle(L("详细输出 -V", "Verbose -V"), isOn: $model.server.verbose)
                optionToggle(L("时间戳 --timestamps", "Timestamps --timestamps"), isOn: $model.server.timestamps)
                Spacer(minLength: 0)
            }
            if model.server.timestamps {
                HStack(alignment: .bottom, spacing: 10) {
                    labeledField(L("时间戳格式（strftime，留空用默认）", "Timestamp Format (strftime, blank = default)")) {
                        monoField("例如 %H:%M:%S", text: $model.server.timestampFormat)
                    }
                    .frame(width: 240)
                    Text(L("会加在每行输出前，解析仍会自动识别。", "Prepended to each output line; parsing still recognizes results."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                    Spacer(minLength: 0)
                }
            }

            expertDisclosure(
                L("接收、调试、文件与认证（专家选项）", "Receive, Debug, File & Authentication (Expert Options)"),
                isExpanded: $showServerExpert
            )
            if showServerExpert {
                Divider().opacity(0.5)
                serverExpertContent
            }
        }
    }

    private var serverExpertContent: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            advancedSectionTitle(L("接收与调试", "Receive & Debug"))
            HStack(alignment: .bottom, spacing: 12) {
                unitField(L("接收超时 --rcv-timeout", "Receive Timeout --rcv-timeout"), placeholder: "120000", text: $model.server.rcvTimeout, unit: "ms", width: 90)
                labeledField(L("调试输出 -d / --debug", "Debug Output -d / --debug")) {
                    Picker(L("调试输出", "Debug Output"), selection: $model.server.debugLevel) {
                        ForEach(Iperf3DebugLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }
                Spacer(minLength: 0)
            }

            Divider().opacity(0.5)
            advancedSectionTitle(L("文件与认证", "File & Authentication"))
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("接收文件 -F（保存客户端发送的数据）", "Receive File -F (sink for data sent by clients)")) {
                    pathField(
                        L("可选，保存路径", "Optional save path"),
                        text: $model.server.filePath,
                        disabled: false,
                        chooseTitle: L("选择接收文件保存位置", "Choose Receive File Destination"),
                        choose: {
                            if let path = chooseSaveFile(
                                title: L("选择接收文件保存位置", "Choose Receive File Destination"),
                                defaultName: "iperf3-received.bin"
                            ) {
                                model.server.filePath = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 330)
                labeledField(L("PID 文件 -I（可选）", "PID File -I (optional)")) {
                    pathField(
                        L("可选，写入进程 PID", "Optional process PID file"),
                        text: $model.server.pidFile,
                        disabled: false,
                        chooseTitle: L("选择 PID 文件保存位置", "Choose PID File Destination"),
                        choose: {
                            if let path = chooseSaveFile(
                                title: L("选择 PID 文件保存位置", "Choose PID File Destination"),
                                defaultName: "iperf3-server.pid"
                            ) {
                                model.server.pidFile = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 280)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                labeledField(L("RSA 私钥 --rsa-private-key-path", "RSA Private Key --rsa-private-key-path")) {
                    pathField(
                        L("可选，未加密的 RSA 私钥", "Optional unencrypted RSA private key"),
                        text: $model.server.rsaPrivateKeyPath,
                        disabled: false,
                        chooseTitle: L("选择 RSA 私钥", "Choose RSA Private Key"),
                        choose: {
                            if let path = chooseExistingFile(title: L("选择 RSA 私钥", "Choose RSA Private Key")) {
                                model.server.rsaPrivateKeyPath = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 340)
                labeledField(L("授权用户文件 --authorized-users-path", "Authorized Users --authorized-users-path")) {
                    pathField(
                        L("可选，username,sha256 列表", "Optional username,sha256 list"),
                        text: $model.server.authorizedUsersPath,
                        disabled: false,
                        chooseTitle: L("选择授权用户文件", "Choose Authorized Users File"),
                        choose: {
                            if let path = chooseExistingFile(title: L("选择授权用户文件", "Choose Authorized Users File")) {
                                model.server.authorizedUsersPath = path
                            }
                        }
                    )
                }
                .frame(maxWidth: 340)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 12) {
                unitField(L("时间偏差阈值 --time-skew-threshold", "Time Skew Threshold --time-skew-threshold"), placeholder: L("可选", "Optional"), text: $model.server.timeSkewThreshold, unit: L("秒", "s"), width: 84)
                optionToggle(L("兼容旧版 PKCS#1 填充 --use-pkcs1-padding", "Legacy PKCS#1 Padding --use-pkcs1-padding"), isOn: $model.server.usePKCS1Padding)
                    .padding(.bottom, 7)
                Spacer(minLength: 0)
            }
            Text(L(
                "认证功能需要 iperf3 在构建时启用 OpenSSL：服务端提供 RSA 私钥与授权用户文件，客户端填写用户名、密码与 RSA 公钥。",
                "Authentication requires iperf3 built with OpenSSL: the server supplies an RSA private key and authorized-users file; the client supplies a username, password and RSA public key."
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Summary

    private func summaryCard(_ summary: Iperf3Summary) -> some View {
        GlassCard(padding: 16, radius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.green)
                    Text(L("测试结果", "Test Results"))
                        .font(.system(size: 13.5, weight: .semibold))
                    if model.summaryMode == .server {
                        TagView(text: L("服务端最近一次测试", "Latest Server Test"), color: Theme.blue)
                    } else {
                        TagView(text: L("客户端", "Client"), color: Theme.accent)
                    }
                    if summary.isUDP {
                        TagView(text: "UDP", color: Theme.amber)
                    } else {
                        TagView(text: "TCP", color: Theme.blue)
                    }
                    TagView(
                        text: summary.isBidirectional ? L("双向", "Bidirectional") : L("单向", "Unidirectional"),
                        color: .secondary
                    )
                    Spacer(minLength: 0)
                }
                VStack(spacing: 0) {
                    ForEach(Array(summary.rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 {
                            Divider().opacity(0.5)
                        }
                        summaryRow(row)
                    }
                }
            }
        }
    }

    private func summaryRow(_ row: Iperf3SummaryRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.roleLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let tag = row.roleTag {
                    Text(tag)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else if !row.isSum {
                    Text("#\(row.streamID)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 110, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.bitrateText)
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(row.transferText) · \(String(format: "%.2f s", row.durationSeconds))")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if let retransmits = row.retransmits {
                    TagView(
                        text: L("重传 \(retransmits)", "Retr \(retransmits)"),
                        color: retransmits == 0 ? Theme.green : Theme.amber
                    )
                }
                if let jitter = row.jitterMS {
                    let jitterTint: Color = jitter <= 1 ? Theme.green : (jitter <= 5 ? Theme.amber : Theme.rose)
                    TagView(text: L("抖动 \(String(format: "%.3f", jitter)) ms", "Jitter \(String(format: "%.3f", jitter)) ms"), color: jitterTint)
                }
                if let lost = row.lostPackets, let total = row.totalPackets, let percent = row.lossPercent {
                    TagView(
                        text: L(
                            "丢包 \(lost)/\(total) (\(String(format: "%.1f", percent))%)",
                            "Loss \(lost)/\(total) (\(String(format: "%.1f", percent))%)"
                        ),
                        color: lost == 0 ? Theme.green : Theme.rose
                    )
                }
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: Output

    private var outputCard: some View {
        GlassCard(padding: 14, radius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: "terminal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(L("实时输出", "Live Output"))
                        .font(.system(size: 13.5, weight: .semibold))
                    if model.isRunning {
                        ProgressView().controlSize(.mini)
                    }
                    Spacer(minLength: 8)
                    Button {
                        copyToPasteboard(model.output)
                    } label: {
                        Label(L("复制输出", "Copy Output"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .disabled(model.output.isEmpty)
                    Button {
                        model.clearOutput()
                    } label: {
                        Label(L("清空", "Clear"), systemImage: "trash")
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .disabled(model.isRunning || model.output.isEmpty)
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        Text(model.output.isEmpty ? L("等待 iperf3 输出…", "Waiting for iperf3 output…") : model.output)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(model.output.isEmpty ? Color.secondary : Color.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(10)
                            .id("iperf3-output-bottom")
                    }
                    .frame(minHeight: 170, maxHeight: 300)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
                    .onChange(of: model.output) { _, _ in
                        proxy.scrollTo("iperf3-output-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: Shared building blocks

    private func expertDisclosure(_ title: String, isExpanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "gearshape.2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.violet.opacity(0.9))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(isExpanded.wrappedValue ? L("收起", "Hide") : L("展开", "Show"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded.wrappedValue ? L("已展开", "Expanded") : L("已收起", "Collapsed"))
    }

    private func cardHeader<Trailing: View>(
        _ title: String,
        symbol: String,
        tint: Color,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            Spacer(minLength: 8)
            trailing()
        }
    }

    private var runningBadge: some View {
        HStack(spacing: 5) {
            ProgressView().controlSize(.mini)
            Text(L("运行中", "Running"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func runningRow(text: String, startedAt: Date) -> some View {
        HStack(spacing: 8) {
            StatusDot(color: Theme.green, pulsing: true)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text(elapsedString(from: startedAt, to: context.date))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.green.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.green.opacity(0.16), lineWidth: 0.8))
    }

    private func elapsedString(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func disclosureHeader(
        _ title: String,
        symbol: String,
        tint: Color,
        isExpanded: Binding<Bool>
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(isExpanded.wrappedValue ? L("收起", "Hide") : L("展开", "Show"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded.wrappedValue ? L("已展开", "Expanded") : L("已收起", "Collapsed"))
    }

    private func advancedSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            content()
        }
    }

    private func unitField(
        _ label: String,
        placeholder: String,
        text: Binding<String>,
        unit: String?,
        width: CGFloat
    ) -> some View {
        labeledField(label) {
            HStack(spacing: 5) {
                monoField(placeholder, text: text)
                    .frame(width: width)
                if let unit {
                    Text(unit)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func monoField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }

    private func secureField(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }

    private func pathField(
        _ placeholder: String,
        text: Binding<String>,
        disabled: Bool,
        chooseTitle: String,
        choose: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            monoField(placeholder, text: text)
                .disabled(disabled)
                .opacity(disabled ? 0.55 : 1)
            Button(action: choose) {
                Image(systemName: "folder")
            }
            .buttonStyle(PlainIconButtonStyle(tint: disabled ? Color.secondary.opacity(0.45) : .secondary, size: 30))
            .disabled(disabled)
            .help(chooseTitle)
            .accessibilityLabel(chooseTitle)
        }
    }

    private func optionToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.checkbox)
            .font(.system(size: 12, weight: .medium))
            .fixedSize()
    }

    private func chooseExistingFile(title: String) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = L("选择", "Choose")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.treatsFilePackagesAsDirectories = false
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func chooseSaveFile(title: String, defaultName: String) -> String? {
        let panel = NSSavePanel()
        panel.title = title
        panel.prompt = L("选择", "Choose")
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
