import Foundation

// MARK: - Binary resolution

/// Where the user-provided iperf3 executable was found.
struct Iperf3BinaryResolution: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case customPath
        case environmentVariable(String)
        case searchPath
    }

    enum Failure: Equatable, Sendable {
        case customPathNotExecutable(String)
        case environmentVariableNotExecutable(name: String, value: String)
        case invalidEnvironmentVariableName(String)
        case notFound
    }

    let path: String?
    let source: Source?
    let failure: Failure?

    var isAvailable: Bool { path != nil }

    var sourceLabel: String {
        switch source {
        case .customPath: L("自定义路径", "Custom path")
        case .environmentVariable(let name): L("环境变量 \(name)", "Environment variable \(name)")
        case .searchPath: L("PATH 与常见安装目录", "PATH and common install folders")
        case nil: ""
        }
    }

    var localizedFailure: String? {
        switch failure {
        case .customPathNotExecutable(let path):
            L("自定义路径不可执行：\(path)", "Custom path is not executable: \(path)")
        case .environmentVariableNotExecutable(let name, let value):
            L("环境变量 \(name) 指向的路径不可执行：\(value)", "Environment variable \(name) does not point to an executable: \(value)")
        case .invalidEnvironmentVariableName(let name):
            L("环境变量名无效：\(name)", "Invalid environment variable name: \(name)")
        case .notFound:
            L(
                "未找到 iperf3 可执行文件。请先自行安装 iperf3（例如 brew install iperf3），或在设置中配置 IPERF3 环境变量 / 自定义路径。",
                "No iperf3 executable was found. Install iperf3 yourself (for example brew install iperf3), or configure the IPERF3 environment variable / a custom path in Settings."
            )
        case nil:
            nil
        }
    }
}

/// Resolves the iperf3 binary without ever bundling or downloading one.
/// Resolution order: custom path → environment variable (default `IPERF3`) → PATH + common install folders.
enum Iperf3BinaryResolver {
    static let defaultEnvironmentVariable = "IPERF3"
    static let executableName = "iperf3"
    static let defaultFallbackDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/local/bin",
        "/usr/bin"
    ]

    static func resolve(
        customPath rawCustomPath: String,
        environmentVariable rawEnvironmentVariable: String,
        environment: [String: String]? = nil,
        pathDirectories: [String]? = nil,
        fallbackDirectories: [String] = defaultFallbackDirectories,
        fileManager: FileManager = .default
    ) -> Iperf3BinaryResolution {
        let env = environment ?? ProcessInfo.processInfo.environment

        let customPath = rawCustomPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customPath.isEmpty {
            let candidate = executableCandidate(expandPath(customPath), fileManager: fileManager)
            if isExecutableFile(candidate, fileManager: fileManager) {
                return Iperf3BinaryResolution(path: candidate, source: .customPath, failure: nil)
            }
            return Iperf3BinaryResolution(
                path: nil,
                source: nil,
                failure: .customPathNotExecutable(expandPath(customPath))
            )
        }

        let rawName = rawEnvironmentVariable.trimmingCharacters(in: .whitespacesAndNewlines)
        let environmentName = rawName.isEmpty ? defaultEnvironmentVariable : rawName
        guard isValidEnvironmentVariableName(environmentName) else {
            return Iperf3BinaryResolution(
                path: nil,
                source: nil,
                failure: .invalidEnvironmentVariableName(environmentName)
            )
        }

        if let rawValue = env[environmentName]?.trimmingCharacters(in: .whitespacesAndNewlines), !rawValue.isEmpty {
            let expanded = expandPath(rawValue)
            let candidate = executableCandidate(expanded, fileManager: fileManager)
            if isExecutableFile(candidate, fileManager: fileManager) {
                return Iperf3BinaryResolution(
                    path: candidate,
                    source: .environmentVariable(environmentName),
                    failure: nil
                )
            }
            return Iperf3BinaryResolution(
                path: nil,
                source: nil,
                failure: .environmentVariableNotExecutable(name: environmentName, value: expanded)
            )
        }

        let pathEntries: [String]
        if let pathDirectories {
            pathEntries = pathDirectories
        } else {
            pathEntries = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        }
        var seen = Set<String>()
        for directory in pathEntries + fallbackDirectories {
            let trimmed = directory.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let expandedDirectory = expandPath(trimmed)
            guard seen.insert(expandedDirectory).inserted else { continue }
            let candidate = (expandedDirectory as NSString).appendingPathComponent(executableName)
            if isExecutableFile(candidate, fileManager: fileManager) {
                return Iperf3BinaryResolution(path: candidate, source: .searchPath, failure: nil)
            }
        }

        return Iperf3BinaryResolution(path: nil, source: nil, failure: .notFound)
    }

    static func expandPath(_ raw: String) -> String {
        (raw as NSString).expandingTildeInPath
    }

    static func isValidEnvironmentVariableName(_ name: String) -> Bool {
        guard let first = name.first, first == "_" || isASCIILetter(first) else { return false }
        return name.allSatisfy { $0 == "_" || isASCIILetter($0) || isASCIIDigit($0) }
    }

    static func isExecutableFile(_ path: String, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return fileManager.isExecutableFile(atPath: path)
    }

    /// Extracts the version from `iperf3 --version` output, e.g. `iperf 3.22.2 (cJSON 1.7.15)` → `3.22.2`.
    static func version(fromVersionOutput output: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"iperf\s+([0-9]+(?:\.[0-9]+)*)"#) else { return nil }
        let range = NSRange(output.startIndex..., in: output)
        guard let match = regex.firstMatch(in: output, range: range),
              let versionRange = Range(match.range(at: 1), in: output) else { return nil }
        return String(output[versionRange])
    }

    private static func executableCandidate(_ path: String, fileManager: FileManager) -> String {
        var isDirectory: ObjCBool = false
        let existsAsDirectory = fileManager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        if existsAsDirectory || path.hasSuffix("/") {
            return (path as NSString).appendingPathComponent(executableName)
        }
        return path
    }

    private static func isASCIILetter(_ character: Character) -> Bool {
        character.isLetter && character.unicodeScalars.allSatisfy(\.isASCII)
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        character.isNumber && character.unicodeScalars.allSatisfy(\.isASCII)
    }
}

// MARK: - Options

enum Iperf3Mode: String, CaseIterable, Identifiable, Sendable {
    case client
    case server

    var id: String { rawValue }

    var title: String {
        switch self {
        case .client: L("客户端", "Client")
        case .server: L("服务端", "Server")
        }
    }
}

enum Iperf3Protocol: String, CaseIterable, Identifiable, Sendable {
    case tcp
    case udp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tcp: "TCP"
        case .udp: "UDP"
        }
    }
}

enum Iperf3Direction: String, CaseIterable, Identifiable, Sendable {
    case forward
    case reverse
    case bidirectional

    var id: String { rawValue }

    var title: String {
        switch self {
        case .forward: L("正向", "Forward")
        case .reverse: L("反向", "Reverse")
        case .bidirectional: L("双向", "Bidirectional")
        }
    }
}

enum Iperf3StopCondition: String, CaseIterable, Identifiable, Sendable {
    case time
    case bytes
    case blocks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .time: L("持续时间", "Duration")
        case .bytes: L("传输字节数", "Bytes")
        case .blocks: L("数据块数", "Blocks")
        }
    }
}

enum Iperf3IPVersion: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case ipv4
    case ipv6

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: L("自动", "Auto")
        case .ipv4: "IPv4"
        case .ipv6: "IPv6"
        }
    }
}

enum Iperf3ReportFormat: String, CaseIterable, Identifiable, Sendable {
    case automatic = ""
    case kbits = "k"
    case mbits = "m"
    case gbits = "g"
    case tbits = "t"
    case kbytes = "K"
    case mbytes = "M"
    case gbytes = "G"
    case tbytes = "T"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: L("自动（iperf3 默认）", "Auto (iperf3 default)")
        case .kbits: "Kbits/sec"
        case .mbits: "Mbits/sec"
        case .gbits: "Gbits/sec"
        case .tbits: "Tbits/sec"
        case .kbytes: "KBytes/sec"
        case .mbytes: "MBytes/sec"
        case .gbytes: "GBytes/sec"
        case .tbytes: "TBytes/sec"
        }
    }

    var flag: String? {
        rawValue.isEmpty ? nil : rawValue
    }
}

enum Iperf3DebugLevel: String, CaseIterable, Identifiable, Sendable {
    case off
    case standard
    case level1
    case level2
    case level3
    case level4

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: L("关闭", "Off")
        case .standard: L("默认 (-d)", "Default (-d)")
        case .level1: L("级别 1", "Level 1")
        case .level2: L("级别 2", "Level 2")
        case .level3: L("级别 3", "Level 3")
        case .level4: L("级别 4", "Level 4")
        }
    }

    var argument: String? {
        switch self {
        case .off: nil
        case .standard: "-d"
        case .level1: "--debug=1"
        case .level2: "--debug=2"
        case .level3: "--debug=3"
        case .level4: "--debug=4"
        }
    }
}

struct Iperf3ClientOptions: Equatable, Sendable {
    var host = ""
    var port = "5201"
    var proto: Iperf3Protocol = .tcp
    var direction: Iperf3Direction = .forward
    var stopCondition: Iperf3StopCondition = .time
    var timeSeconds = "10"
    var byteCount = ""
    var blockCount = ""
    var parallel = "1"
    var bitrate = ""
    var omitSeconds = ""
    var length = ""
    var windowSize = ""
    var mss = ""
    var noDelay = false
    var zerocopy = false
    var ipVersion: Iperf3IPVersion = .automatic
    var bindAddress = ""
    var bindDevice = ""
    var reportFormat: Iperf3ReportFormat = .automatic
    var reportInterval = ""
    var pidFile = ""
    var debugLevel: Iperf3DebugLevel = .off
    var tos = ""
    var dscp = ""
    var clientPort = ""
    var connectTimeout = ""
    var rcvTimeout = ""
    var pacingTimer = ""
    var getServerOutput = false
    var verbose = false
    var timestamps = false
    var timestampFormat = ""
    var udpCounters64 = false
    var repeatingPayload = false
    var skipRxCopy = false
    var dontFragment = false
    var title = ""
    var extraData = ""
    var filePath = ""
    var username = ""
    var password = ""
    var rsaPublicKeyPath = ""
}

struct Iperf3ServerOptions: Equatable, Sendable {
    var port = "5201"
    var oneOff = false
    var ipVersion: Iperf3IPVersion = .automatic
    var bindAddress = ""
    var bindDevice = ""
    var reportFormat: Iperf3ReportFormat = .automatic
    var reportInterval = ""
    var pidFile = ""
    var debugLevel: Iperf3DebugLevel = .off
    var verbose = false
    var timestamps = false
    var timestampFormat = ""
    var rcvTimeout = ""
    var serverBitrateLimit = ""
    var idleTimeout = ""
    var serverMaxDuration = ""
    var filePath = ""
    var rsaPrivateKeyPath = ""
    var authorizedUsersPath = ""
    var timeSkewThreshold = ""
    var usePKCS1Padding = false
}

// MARK: - Command builder

struct Iperf3BuildError: LocalizedError, Equatable, Sendable {
    let field: String
    let reason: String

    var errorDescription: String? { "\(field): \(reason)" }
}

enum Iperf3CommandBuilder {
    static let maxParallelStreams = 128
    static let maxDurationSeconds = 86_400

    // MARK: Client

    static func clientArguments(_ options: Iperf3ClientOptions) throws -> [String] {
        let hostField = L("服务器地址", "Server address")
        guard let host = NetworkToolsService.sanitizeHost(options.host) else {
            throw Iperf3BuildError(
                field: hostField,
                reason: L("请输入有效的主机名或 IP 地址", "enter a valid hostname or IP address")
            )
        }
        let port = try requiredInt(options.port, field: L("端口", "Port"), range: 1...65_535)

        var args = ["-c", host, "-p", String(port)]

        if options.proto == .udp {
            args.append("-u")
        }

        switch options.direction {
        case .forward: break
        case .reverse: args.append("-R")
        case .bidirectional: args.append("--bidir")
        }

        switch options.stopCondition {
        case .time:
            let seconds = try requiredInt(
                options.timeSeconds,
                field: L("持续时间", "Duration"),
                range: 1...maxDurationSeconds
            )
            args += ["-t", String(seconds)]
        case .bytes:
            let value = try requiredUnitValue(
                options.byteCount,
                field: L("传输字节数", "Bytes"),
                allowSlash: false
            )
            args += ["-n", value]
        case .blocks:
            let value = try requiredUnitValue(
                options.blockCount,
                field: L("数据块数", "Blocks"),
                allowSlash: false
            )
            args += ["-k", value]
        }

        let parallel = try requiredInt(
            options.parallel,
            field: L("并行流数", "Parallel streams"),
            range: 1...maxParallelStreams
        )
        if parallel != 1 {
            args += ["-P", String(parallel)]
        }

        if let bitrate = try optionalUnitValue(options.bitrate, field: L("目标带宽", "Target bitrate"), allowSlash: true) {
            args += ["-b", bitrate]
        }
        if let omit = try optionalInt(options.omitSeconds, field: L("省略前 N 秒", "Omit seconds"), range: 0...maxDurationSeconds) {
            args += ["-O", String(omit)]
        }
        if let length = try optionalUnitValue(options.length, field: L("缓冲区长度", "Buffer length"), allowSlash: false) {
            args += ["-l", length]
        }
        if let window = try optionalUnitValue(options.windowSize, field: L("套接字缓冲区", "Socket buffer"), allowSlash: false) {
            args += ["-w", window]
        }

        if options.proto == .tcp {
            if let mss = try optionalInt(options.mss, field: L("MSS", "MSS"), range: 1...65_535) {
                args += ["-M", String(mss)]
            }
            if options.noDelay {
                args.append("-N")
            }
            if options.zerocopy {
                args.append("-Z")
            }
        }

        switch options.ipVersion {
        case .automatic: break
        case .ipv4: args.append("-4")
        case .ipv6: args.append("-6")
        }

        if let bindAddress = try optionalHost(options.bindAddress, field: L("绑定地址", "Bind address")) {
            args += ["-B", bindAddress]
        }
        if let bindDevice = try optionalDevice(options.bindDevice) {
            args += ["--bind-dev", bindDevice]
        }
        if let format = options.reportFormat.flag {
            args += ["-f", format]
        }
        if let interval = try optionalInt(options.reportInterval, field: L("报告间隔", "Report interval"), range: 0...3600) {
            args += ["-i", String(interval)]
        }
        if let pidFile = try optionalPath(options.pidFile, field: L("PID 文件", "PID file")) {
            args += ["-I", pidFile]
        }
        if let tos = try optionalTOS(options.tos) {
            args += ["-S", tos]
        }
        if let dscp = try optionalDSCP(options.dscp) {
            args += ["--dscp", dscp]
        }
        if let cport = try optionalInt(options.clientPort, field: L("客户端端口", "Client port"), range: 1...65_535) {
            args += ["--cport", String(cport)]
        }
        if let connectTimeout = try optionalInt(
            options.connectTimeout,
            field: L("连接超时", "Connect timeout"),
            range: 1...86_400_000
        ) {
            args += ["--connect-timeout", String(connectTimeout)]
        }
        if let rcvTimeout = try optionalInt(
            options.rcvTimeout,
            field: L("接收超时", "Receive timeout"),
            range: 1...86_400_000
        ) {
            args += ["--rcv-timeout", String(rcvTimeout)]
        }
        if let pacing = try optionalInt(
            options.pacingTimer,
            field: L("Pacing 定时器", "Pacing timer"),
            range: 0...10_000_000
        ) {
            args += ["--pacing-timer", String(pacing)]
        }
        if options.getServerOutput {
            args.append("--get-server-output")
        }
        if options.verbose {
            args.append("-V")
        }
        if let debug = options.debugLevel.argument {
            args.append(debug)
        }
        if let timestamp = try timestampArgument(enabled: options.timestamps, format: options.timestampFormat) {
            args.append(timestamp)
        }

        if options.proto == .udp {
            if options.udpCounters64 {
                args.append("--udp-counters-64bit")
            }
            if options.repeatingPayload {
                args.append("--repeating-payload")
            }
            if options.skipRxCopy {
                args.append("--skip-rx-copy")
            }
        }
        if options.dontFragment {
            args.append("--dont-fragment")
        }
        if let title = try optionalText(options.title, field: L("测试标题", "Title"), maxLength: 128) {
            args += ["-T", title]
        }
        if let extraData = try optionalText(options.extraData, field: L("附加数据", "Extra data"), maxLength: 512) {
            args += ["--extra-data", extraData]
        }

        if let filePath = try optionalPath(options.filePath, field: L("文件", "File")) {
            guard options.proto != .udp else {
                throw Iperf3BuildError(
                    field: L("文件", "File"),
                    reason: L("UDP 模式不支持 -F 文件传输", "-F file mode is not available with UDP")
                )
            }
            args += ["-F", filePath]
        }

        let username = try optionalText(options.username, field: L("用户名", "Username"), maxLength: 128, allowSpaces: false)
        if let username {
            guard !options.password.isEmpty else {
                throw Iperf3BuildError(
                    field: L("密码", "Password"),
                    reason: L("填写用户名后需要同时填写密码（通过 IPERF3_PASSWORD 传递）", "enter a password after setting a username (passed via IPERF3_PASSWORD)")
                )
            }
            let passwordIsValid = options.password.count <= 512
                && options.password.unicodeScalars.allSatisfy { scalar in
                    scalar.value != 0 && scalar.value != 10 && scalar.value != 13 && scalar.properties.generalCategory != .control
                }
            guard passwordIsValid else {
                throw Iperf3BuildError(
                    field: L("密码", "Password"),
                    reason: L("密码过长或包含控制字符", "password is too long or contains control characters")
                )
            }
            args += ["--username", username]
        } else if !options.password.isEmpty {
            throw Iperf3BuildError(
                field: L("密码", "Password"),
                reason: L("填写密码前需要先填写用户名", "enter a username before setting a password")
            )
        }
        if let publicKey = try optionalPath(options.rsaPublicKeyPath, field: L("RSA 公钥", "RSA public key")) {
            args += ["--rsa-public-key-path", publicKey]
        }

        // Always flush interval reports immediately so the live output updates during a test.
        args.append("--forceflush")
        return args
    }

    /// Password is passed through `IPERF3_PASSWORD` instead of argv so it never appears in process listings.
    static func clientEnvironment(_ options: Iperf3ClientOptions) -> [String: String] {
        guard !options.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !options.password.isEmpty else { return [:] }
        return ["IPERF3_PASSWORD": options.password]
    }

    // MARK: Server

    static func serverArguments(_ options: Iperf3ServerOptions) throws -> [String] {
        let port = try requiredInt(options.port, field: L("端口", "Port"), range: 1...65_535)
        var args = ["-s", "-p", String(port)]

        if options.oneOff {
            args.append("-1")
        }
        switch options.ipVersion {
        case .automatic: break
        case .ipv4: args.append("-4")
        case .ipv6: args.append("-6")
        }

        if let bindAddress = try optionalHost(options.bindAddress, field: L("绑定地址", "Bind address")) {
            args += ["-B", bindAddress]
        }
        if let bindDevice = try optionalDevice(options.bindDevice) {
            args += ["--bind-dev", bindDevice]
        }
        if let format = options.reportFormat.flag {
            args += ["-f", format]
        }
        if let interval = try optionalInt(options.reportInterval, field: L("报告间隔", "Report interval"), range: 0...3600) {
            args += ["-i", String(interval)]
        }
        if let pidFile = try optionalPath(options.pidFile, field: L("PID 文件", "PID file")) {
            args += ["-I", pidFile]
        }
        if options.verbose {
            args.append("-V")
        }
        if let debug = options.debugLevel.argument {
            args.append(debug)
        }
        if let timestamp = try timestampArgument(enabled: options.timestamps, format: options.timestampFormat) {
            args.append(timestamp)
        }
        if let rcvTimeout = try optionalInt(
            options.rcvTimeout,
            field: L("接收超时", "Receive timeout"),
            range: 1...86_400_000
        ) {
            args += ["--rcv-timeout", String(rcvTimeout)]
        }
        if let limit = try optionalUnitValue(
            options.serverBitrateLimit,
            field: L("服务端带宽上限", "Server bitrate limit"),
            allowSlash: true
        ) {
            args += ["--server-bitrate-limit", limit]
        }
        if let idleTimeout = try optionalInt(
            options.idleTimeout,
            field: L("空闲超时", "Idle timeout"),
            range: 1...maxDurationSeconds
        ) {
            args += ["--idle-timeout", String(idleTimeout)]
        }
        if let maxDuration = try optionalInt(
            options.serverMaxDuration,
            field: L("最大测试时长", "Max test duration"),
            range: 1...maxDurationSeconds
        ) {
            args += ["--server-max-duration", String(maxDuration)]
        }
        if let filePath = try optionalPath(options.filePath, field: L("接收文件", "Receive file")) {
            args += ["-F", filePath]
        }
        if let privateKey = try optionalPath(options.rsaPrivateKeyPath, field: L("RSA 私钥", "RSA private key")) {
            args += ["--rsa-private-key-path", privateKey]
        }
        if let users = try optionalPath(options.authorizedUsersPath, field: L("授权用户文件", "Authorized users file")) {
            args += ["--authorized-users-path", users]
        }
        if let skew = try optionalInt(
            options.timeSkewThreshold,
            field: L("时间偏差阈值", "Time skew threshold"),
            range: 0...maxDurationSeconds
        ) {
            args += ["--time-skew-threshold", String(skew)]
        }
        if options.usePKCS1Padding {
            args.append("--use-pkcs1-padding")
        }

        args.append("--forceflush")
        return args
    }

    // MARK: Validation helpers

    private static func optionalInt(_ raw: String, field: String, range: ClosedRange<Int>) throws -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try requiredInt(trimmed, field: field, range: range)
    }

    private static func requiredInt(_ raw: String, field: String, range: ClosedRange<Int>) throws -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), range.contains(value) else {
            throw Iperf3BuildError(
                field: field,
                reason: L("请输入 \(range.lowerBound)–\(range.upperBound) 之间的整数", "enter a whole number between \(range.lowerBound) and \(range.upperBound)")
            )
        }
        return value
    }

    private static func optionalUnitValue(_ raw: String, field: String, allowSlash: Bool) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pattern = allowSlash
            ? #"^[0-9]+(?:\.[0-9]+)?[KMGT]?(?:/[0-9]+)?$"#
            : #"^[0-9]+(?:\.[0-9]+)?[KMGT]?$"#
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
            throw Iperf3BuildError(
                field: field,
                reason: allowSlash
                    ? L("格式应为数值加可选 K/M/G/T 单位，可带 /秒数（如 100M 或 100M/5）", "use a number with optional K/M/G/T unit and optional /seconds (e.g. 100M or 100M/5)")
                    : L("格式应为数值加可选 K/M/G/T 单位（如 1M）", "use a number with optional K/M/G/T unit (e.g. 1M)")
            )
        }
        return trimmed
    }

    private static func requiredUnitValue(_ raw: String, field: String, allowSlash: Bool) throws -> String {
        guard let value = try optionalUnitValue(raw, field: field, allowSlash: allowSlash) else {
            throw Iperf3BuildError(
                field: field,
                reason: L("不能为空", "cannot be empty")
            )
        }
        return value
    }

    private static func optionalHost(_ raw: String, field: String) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let host = NetworkToolsService.sanitizeHost(trimmed) else {
            throw Iperf3BuildError(
                field: field,
                reason: L("请输入有效的地址（可带 %网卡）", "enter a valid address (optionally with %interface)")
            )
        }
        return host
    }

    private static func optionalDevice(_ raw: String) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-:")
        guard trimmed.count <= 64, !trimmed.hasPrefix("-"),
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw Iperf3BuildError(
                field: L("绑定网卡", "Bind device"),
                reason: L("请输入有效的网卡名（如 en0）", "enter a valid interface name (e.g. en0)")
            )
        }
        return trimmed
    }

    private static func optionalTOS(_ raw: String) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        let value: Int?
        if lower.hasPrefix("0x") {
            value = Int(lower.dropFirst(2), radix: 16)
        } else if lower.count > 1, lower.hasPrefix("0") {
            value = Int(lower.dropFirst(), radix: 8)
        } else {
            value = Int(lower, radix: 10)
        }
        guard let value, (0...255).contains(value) else {
            throw Iperf3BuildError(
                field: L("TOS", "TOS"),
                reason: L("请输入 0–255 之间的值（支持十进制、0x 十六进制或 0 开头八进制）", "enter a value from 0 to 255 (decimal, 0x hex or leading-zero octal)")
            )
        }
        return trimmed
    }

    private static let dscpSymbols: Set<String> = [
        "af11", "af12", "af13", "af21", "af22", "af23", "af31", "af32", "af33", "af41", "af42", "af43",
        "cs1", "cs2", "cs3", "cs4", "cs5", "cs6", "cs7", "ef", "va", "lowdelay", "throughput", "reliability"
    ]

    private static func optionalDSCP(_ raw: String) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if dscpSymbols.contains(lower) {
            return lower
        }
        let value: Int?
        if lower.hasPrefix("0x") {
            value = Int(lower.dropFirst(2), radix: 16)
        } else if lower.count > 1, lower.hasPrefix("0") {
            value = Int(lower.dropFirst(), radix: 8)
        } else {
            value = Int(lower, radix: 10)
        }
        guard let value, (0...63).contains(value) else {
            throw Iperf3BuildError(
                field: L("DSCP", "DSCP"),
                reason: L("请输入 0–63 或符号（如 ef、af41、cs1）", "enter 0–63 or a symbol such as ef, af41 or cs1")
            )
        }
        return trimmed
    }

    private static func timestampArgument(enabled: Bool, format: String) throws -> String? {
        guard enabled else { return nil }
        let trimmed = format.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "--timestamps" }
        guard trimmed.count <= 128, !trimmed.contains(where: \.isNewline), !trimmed.contains("\0") else {
            throw Iperf3BuildError(
                field: L("时间戳格式", "Timestamp format"),
                reason: L("格式过长或包含换行 / 控制字符", "format is too long or contains line breaks / control characters")
            )
        }
        let cleaned = trimmed.hasPrefix("=") ? String(trimmed.dropFirst()) : trimmed
        guard !cleaned.isEmpty else { return "--timestamps" }
        return "--timestamps=\(cleaned)"
    }

    private static func optionalText(
        _ raw: String,
        field: String,
        maxLength: Int,
        allowSpaces: Bool = true
    ) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= maxLength else {
            throw Iperf3BuildError(field: field, reason: L("长度不能超过 \(maxLength) 个字符", "must be at most \(maxLength) characters"))
        }
        guard !trimmed.hasPrefix("-") else {
            throw Iperf3BuildError(field: field, reason: L("不能以 - 开头", "cannot start with -"))
        }
        let invalid = trimmed.unicodeScalars.contains { scalar in
            scalar.value == 0 || scalar.value == 10 || scalar.value == 13 || scalar.properties.generalCategory == .control
        }
        guard !invalid, allowSpaces || !trimmed.contains(where: \.isWhitespace) else {
            throw Iperf3BuildError(field: field, reason: L("包含不支持的字符或空白", "contains unsupported characters or whitespace"))
        }
        return trimmed
    }

    private static func optionalPath(_ raw: String, field: String) throws -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= 1024 else {
            throw Iperf3BuildError(field: field, reason: L("路径不能超过 1024 个字符", "path must be at most 1024 characters"))
        }
        guard !trimmed.hasPrefix("-") else {
            throw Iperf3BuildError(field: field, reason: L("路径不能以 - 开头", "path cannot start with -"))
        }
        let invalid = trimmed.unicodeScalars.contains { scalar in
            scalar.value == 0 || scalar.value == 10 || scalar.value == 13 || scalar.properties.generalCategory == .control
        }
        guard !invalid else {
            throw Iperf3BuildError(field: field, reason: L("路径不能包含换行或控制字符", "path cannot contain line breaks or control characters"))
        }
        return Iperf3BinaryResolver.expandPath(trimmed)
    }
}

// MARK: - Output parsing

struct Iperf3SummaryRow: Equatable, Sendable {
    enum Role: String, Sendable {
        case sender
        case receiver
    }

    let streamID: String
    let roleTag: String?
    let role: Role
    let startSeconds: Double
    let endSeconds: Double
    let transferBytes: Double
    let transferText: String
    let bitrateBitsPerSecond: Double?
    let bitrateText: String
    let retransmits: Int?
    let jitterMS: Double?
    let lostPackets: Int?
    let totalPackets: Int?
    let lossPercent: Double?

    var durationSeconds: Double { max(0, endSeconds - startSeconds) }

    var isSum: Bool { streamID == "SUM" }

    var roleLabel: String {
        let base: String
        if let roleTag {
            let upper = roleTag.uppercased()
            switch upper {
            case "TX-C": base = L("客户端发送", "Client TX")
            case "RX-C": base = L("客户端接收", "Client RX")
            case "TX-S": base = L("服务端发送", "Server TX")
            case "RX-S": base = L("服务端接收", "Server RX")
            default: base = "\(upper) \(role == .sender ? L("发送", "Sender") : L("接收", "Receiver"))"
            }
        } else {
            base = role == .sender ? L("发送端", "Sender") : L("接收端", "Receiver")
        }
        return isSum ? L("合计", "Total") + " · " + base : base
    }
}

struct Iperf3Summary: Equatable, Sendable {
    let rows: [Iperf3SummaryRow]

    var isUDP: Bool {
        rows.contains { $0.jitterMS != nil || $0.totalPackets != nil }
    }

    /// Bidirectional tests are the only ones where iperf3 tags rows with TX/RX roles;
    /// parallel unidirectional tests repeat sender/receiver rows and add `[SUM]` rows instead.
    var isBidirectional: Bool {
        rows.contains { $0.roleTag != nil }
    }

    /// Receiver-side throughput is the useful end-to-end result when available.
    var primaryRow: Iperf3SummaryRow? {
        rows.last(where: { $0.role == .receiver }) ?? rows.last
    }
}

enum Iperf3OutputParser {
    private static let summaryPattern =
        #"(?:^|\s)\[\s*(\d+|SUM)\s*\](?:\[([^\]]+)\])?\s+([0-9]+(?:\.[0-9]+)?)-([0-9]+(?:\.[0-9]+)?)\s+sec\s+([0-9]+(?:\.[0-9]+)?)\s+([KMGT]?Bytes)\s+([0-9]+(?:\.[0-9]+)?)\s+([KMGT]?(?:bits|Bytes)/sec)(.*?)\s+(sender|receiver)\s*$"#

    /// Parses the final summary rows from an iperf3 run. Client output takes the client's own
    /// summary block (the first one, even when `--get-server-output` appends server output);
    /// server output takes the most recent test block.
    static func summary(from output: String, mode: Iperf3Mode) -> Iperf3Summary? {
        let groups = summaryGroups(in: output)
        let rows: [Iperf3SummaryRow]?
        switch mode {
        case .client: rows = groups.first
        case .server: rows = groups.last
        }
        guard let rows, !rows.isEmpty else { return nil }
        return Iperf3Summary(rows: rows)
    }

    static func summaryGroups(in output: String) -> [[Iperf3SummaryRow]] {
        guard let regex = try? NSRegularExpression(pattern: summaryPattern) else { return [] }
        var groups: [[Iperf3SummaryRow]] = []
        var current: [Iperf3SummaryRow] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if !current.isEmpty, isTestBoundary(line) {
                groups.append(current)
                current = []
            }
            if let row = parseSummaryRow(line, regex: regex) {
                current.append(row)
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }
        return groups
    }

    /// Finds the latest `(test #N)` marker printed by an iperf3 server.
    static func latestTestNumber(in output: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\(test #(\d+)\)"#) else { return nil }
        let range = NSRange(output.startIndex..., in: output)
        let matches = regex.matches(in: output, range: range)
        guard let last = matches.last, let numberRange = Range(last.range(at: 1), in: output) else { return nil }
        return Int(output[numberRange])
    }

    static func isServerListening(in output: String) -> Bool {
        output.contains("Server listening on")
    }

    /// Extracts a human-readable error message from iperf3 output / stderr.
    static func errorMessage(from output: String) -> String? {
        let lines = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let errorLine = lines.last(where: { $0.contains("iperf3: error") }) {
            return cleanedIperfError(errorLine)
        }
        if let optionLine = lines.last(where: {
            $0.contains("unrecognized option") || $0.contains("invalid option") || $0.contains("iperf3: option")
        }) {
            return cleanedIperfError(optionLine)
        }
        if lines.contains(where: { $0.hasPrefix("Usage: iperf3") }) {
            return L("iperf3 参数无效，请检查高级参数", "Invalid iperf3 arguments; check the advanced options")
        }
        if let other = lines.last(where: { $0.contains("iperf3: ") }) {
            return cleanedIperfError(other)
        }
        return lines.last
    }

    // MARK: Internals

    private static func cleanedIperfError(_ line: String) -> String {
        var message = line
        if let range = message.range(of: "iperf3:") {
            message = String(message[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if message.hasPrefix("error - ") {
            message.removeFirst("error - ".count)
        } else if message.hasPrefix("error: ") {
            message.removeFirst("error: ".count)
        }
        return message
    }

    private static func isTestBoundary(_ line: String) -> Bool {
        line.contains("Connecting to host")
            || line.contains("Accepted connection from")
            || line.contains("Server listening on")
    }

    private static func parseSummaryRow(_ line: String, regex: NSRegularExpression) -> Iperf3SummaryRow? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range) else { return nil }
        guard let streamID = capture(match, at: 1, in: line, regex: regex),
              let startText = capture(match, at: 3, in: line, regex: regex),
              let endText = capture(match, at: 4, in: line, regex: regex),
              let transferValue = capture(match, at: 5, in: line, regex: regex),
              let transferUnit = capture(match, at: 6, in: line, regex: regex),
              let bitrateValue = capture(match, at: 7, in: line, regex: regex),
              let bitrateUnit = capture(match, at: 8, in: line, regex: regex),
              let roleText = capture(match, at: 10, in: line, regex: regex),
              let role = Iperf3SummaryRow.Role(rawValue: roleText),
              let start = Double(startText),
              let end = Double(endText),
              let transferNumber = Double(transferValue),
              let bitrateNumber = Double(bitrateValue) else { return nil }

        let roleTag = capture(match, at: 2, in: line, regex: regex)
        let tail = capture(match, at: 9, in: line, regex: regex) ?? ""

        let transferText = "\(transferValue) \(transferUnit)"
        let bitrateText = "\(bitrateValue) \(bitrateUnit)"
        let transferBytes = transferNumber * byteMultiplier(transferUnit)
        let bitsPerSecond = bitrateNumber * bitrateMultiplier(bitrateUnit)

        var jitterMS: Double?
        var lostPackets: Int?
        var totalPackets: Int?
        var lossPercent: Double?
        if let loss = captures(#"(\d+)/(\d+)\s*\(([0-9]+(?:\.[0-9]+)?)%\)"#, in: tail),
           let lost = Int(loss[0]), let total = Int(loss[1]), let percent = Double(loss[2]) {
            lostPackets = lost
            totalPackets = total
            lossPercent = percent
            if let jitter = captures(#"([0-9]+(?:\.[0-9]+)?)\s*ms\b"#, in: tail), let value = Double(jitter[0]) {
                jitterMS = value
            }
        }

        var retransmits: Int?
        if jitterMS == nil, lossPercent == nil,
           let digits = captures(#"^\s*(\d+)(?:\s|$)"#, in: tail), let value = Int(digits[0]) {
            retransmits = value
        }

        return Iperf3SummaryRow(
            streamID: streamID,
            roleTag: roleTag,
            role: role,
            startSeconds: start,
            endSeconds: end,
            transferBytes: transferBytes,
            transferText: transferText,
            bitrateBitsPerSecond: bitsPerSecond,
            bitrateText: bitrateText,
            retransmits: retransmits,
            jitterMS: jitterMS,
            lostPackets: lostPackets,
            totalPackets: totalPackets,
            lossPercent: lossPercent
        )
    }

    private static func capture(_ match: NSTextCheckingResult, at index: Int, in text: String, regex: NSRegularExpression) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    private static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        var results: [String] = []
        for index in 1..<match.numberOfRanges {
            guard let swiftRange = Range(match.range(at: index), in: text) else { return nil }
            results.append(String(text[swiftRange]))
        }
        return results
    }

    private static func byteMultiplier(_ unit: String) -> Double {
        switch unit {
        case "KBytes": 1_024
        case "MBytes": 1_048_576
        case "GBytes": 1_073_741_824
        case "TBytes": 1_099_511_627_776
        default: 1
        }
    }

    private static func bitrateMultiplier(_ unit: String) -> Double {
        let isBytes = unit.hasPrefix("K") && unit.contains("Bytes") || unit.hasPrefix("M") && unit.contains("Bytes")
            || unit.hasPrefix("G") && unit.contains("Bytes") || unit.hasPrefix("T") && unit.contains("Bytes")
        let base: Double
        if unit.hasPrefix("K") { base = 1_000 }
        else if unit.hasPrefix("M") { base = 1_000_000 }
        else if unit.hasPrefix("G") { base = 1_000_000_000 }
        else if unit.hasPrefix("T") { base = 1_000_000_000_000 }
        else { base = 1 }
        return base * (isBytes ? 8 : 1)
    }
}

/// Keeps launched iperf3 processes reachable so they can be terminated when the app quits.
final class Iperf3ProcessRegistry: @unchecked Sendable {
    static let shared = Iperf3ProcessRegistry()

    private let lock = NSLock()
    private var handles: [ObjectIdentifier: ProcessHandle] = [:]

    func add(_ handle: ProcessHandle) {
        lock.lock()
        handles[ObjectIdentifier(handle)] = handle
        lock.unlock()
    }

    func remove(_ handle: ProcessHandle) {
        lock.lock()
        handles.removeValue(forKey: ObjectIdentifier(handle))
        lock.unlock()
    }

    func terminateAll() {
        lock.lock()
        let current = Array(handles.values)
        handles.removeAll()
        lock.unlock()
        for handle in current {
            handle.terminate()
        }
    }
}

/// Thread-safe slot so a view model's deinit can terminate its child process without touching actor state.
final class Iperf3ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: ProcessHandle?

    deinit {
        terminate()
    }

    func set(_ handle: ProcessHandle) {
        lock.lock()
        self.handle = handle
        lock.unlock()
    }

    func clear() {
        lock.lock()
        handle = nil
        lock.unlock()
    }

    func terminate() {
        lock.lock()
        let current = handle
        lock.unlock()
        current?.terminate()
    }
}
