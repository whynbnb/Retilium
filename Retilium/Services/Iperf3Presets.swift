import Foundation

/// Common client scenarios. Selecting one fills the form and checks the matching advanced options
/// while preserving connection / authentication context the user already entered.
enum Iperf3ClientPreset: String, CaseIterable, Identifiable, Sendable {
    case quickCheck
    case tcpUpload
    case tcpDownload
    case tcpBidirectional
    case udpQuality
    case multiStream
    case stability

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quickCheck: L("快速验证", "Quick Check")
        case .tcpUpload: L("TCP 上行", "TCP Upload")
        case .tcpDownload: L("TCP 下行", "TCP Download")
        case .tcpBidirectional: L("TCP 双向", "TCP Bidirectional")
        case .udpQuality: L("UDP 抖动 / 丢包", "UDP Jitter / Loss")
        case .multiStream: L("多线程压测", "Multi-Stream")
        case .stability: L("长时稳定性", "Stability")
        }
    }

    var symbol: String {
        switch self {
        case .quickCheck: "bolt.fill"
        case .tcpUpload: "arrow.up.circle.fill"
        case .tcpDownload: "arrow.down.circle.fill"
        case .tcpBidirectional: "arrow.left.arrow.right.circle.fill"
        case .udpQuality: "waveform.path.ecg"
        case .multiStream: "square.stack.3d.up.fill"
        case .stability: "hourglass"
        }
    }

    /// Short description of what the preset configured, shown below the preset chips.
    var summary: String {
        switch self {
        case .quickCheck:
            L("TCP 正向 · 3 秒 · 1 并行流 · 每 1 秒报告", "TCP forward · 3 s · 1 stream · report every 1 s")
        case .tcpUpload:
            L("TCP 正向 · 10 秒 · 4 并行流 · 省略前 1 秒 · 每 1 秒报告", "TCP forward · 10 s · 4 streams · omit first 1 s · report every 1 s")
        case .tcpDownload:
            L("TCP 反向 · 10 秒 · 4 并行流 · 省略前 1 秒 · 每 1 秒报告", "TCP reverse · 10 s · 4 streams · omit first 1 s · report every 1 s")
        case .tcpBidirectional:
            L("TCP 双向 · 10 秒 · 2 并行流 · 省略前 1 秒 · 每 1 秒报告", "TCP bidirectional · 10 s · 2 streams · omit first 1 s · report every 1 s")
        case .udpQuality:
            L("UDP · 100 Mbit/s · 10 秒 · 1 并行流 · 64 位计数器 · 省略前 1 秒", "UDP · 100 Mbit/s · 10 s · 1 stream · 64-bit counters · omit first 1 s")
        case .multiStream:
            L("TCP 正向 · 10 秒 · 8 并行流 · 省略前 2 秒 · 每 1 秒报告", "TCP forward · 10 s · 8 streams · omit first 2 s · report every 1 s")
        case .stability:
            L("TCP 正向 · 60 秒 · 4 并行流 · 省略前 2 秒 · 每 5 秒报告", "TCP forward · 60 s · 4 streams · omit first 2 s · report every 5 s")
        }
    }

    /// Default client options while keeping fields that describe *where/how* to connect.
    static func defaults(preserving current: Iperf3ClientOptions) -> Iperf3ClientOptions {
        var options = Iperf3ClientOptions()
        options.host = current.host
        options.port = current.port
        options.ipVersion = current.ipVersion
        options.bindAddress = current.bindAddress
        options.bindDevice = current.bindDevice
        options.username = current.username
        options.password = current.password
        options.rsaPublicKeyPath = current.rsaPublicKeyPath
        return options
    }

    func apply(to current: Iperf3ClientOptions) -> Iperf3ClientOptions {
        var options = Self.defaults(preserving: current)
        switch self {
        case .quickCheck:
            options.reportInterval = "1"
            options.timeSeconds = "3"
        case .tcpUpload:
            options.reportInterval = "1"
            options.timeSeconds = "10"
            options.parallel = "4"
            options.omitSeconds = "1"
        case .tcpDownload:
            options.reportInterval = "1"
            options.direction = .reverse
            options.timeSeconds = "10"
            options.parallel = "4"
            options.omitSeconds = "1"
        case .tcpBidirectional:
            options.reportInterval = "1"
            options.direction = .bidirectional
            options.timeSeconds = "10"
            options.parallel = "2"
            options.omitSeconds = "1"
        case .udpQuality:
            options.reportInterval = "1"
            options.proto = .udp
            options.bitrate = "100M"
            options.timeSeconds = "10"
            options.omitSeconds = "1"
            options.udpCounters64 = true
        case .multiStream:
            options.reportInterval = "1"
            options.timeSeconds = "10"
            options.parallel = "8"
            options.omitSeconds = "2"
        case .stability:
            options.reportInterval = "5"
            options.timeSeconds = "60"
            options.parallel = "4"
            options.omitSeconds = "2"
        }
        return options
    }

    /// True when the scenario-defining fields still match the preset (connection context may differ).
    func matches(_ options: Iperf3ClientOptions) -> Bool {
        options == apply(to: options)
    }
}

/// Common server scenarios. Connection and authentication context is preserved.
enum Iperf3ServerPreset: String, CaseIterable, Identifiable, Sendable {
    case standard
    case oneOff
    case limited

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: L("标准常驻", "Standard")
        case .oneOff: L("单次后退出", "One-Off")
        case .limited: L("限速限时", "Limited")
        }
    }

    var symbol: String {
        switch self {
        case .standard: "server.rack"
        case .oneOff: "1.circle"
        case .limited: "timer"
        }
    }

    var summary: String {
        switch self {
        case .standard:
            L("前台常驻 · 每 1 秒报告 · 不限带宽与时长", "Foreground server · report every 1 s · no bitrate or duration limit")
        case .oneOff:
            L("处理 1 个客户端后退出 · 空闲 60 秒自动退出 · 每 1 秒报告", "Exit after one client · 60 s idle timeout · report every 1 s")
        case .limited:
            L("带宽上限 100M/5 · 最大测试时长 60 秒 · 每 2 秒报告", "Bitrate limit 100M/5 · max test duration 60 s · report every 2 s")
        }
    }

    static func defaults(preserving current: Iperf3ServerOptions) -> Iperf3ServerOptions {
        var options = Iperf3ServerOptions()
        options.port = current.port
        options.ipVersion = current.ipVersion
        options.bindAddress = current.bindAddress
        options.bindDevice = current.bindDevice
        options.rsaPrivateKeyPath = current.rsaPrivateKeyPath
        options.authorizedUsersPath = current.authorizedUsersPath
        options.timeSkewThreshold = current.timeSkewThreshold
        options.usePKCS1Padding = current.usePKCS1Padding
        return options
    }

    func apply(to current: Iperf3ServerOptions) -> Iperf3ServerOptions {
        var options = Self.defaults(preserving: current)
        switch self {
        case .standard:
            options.reportInterval = "1"
        case .oneOff:
            options.reportInterval = "1"
            options.oneOff = true
            options.idleTimeout = "60"
        case .limited:
            options.reportInterval = "2"
            options.serverBitrateLimit = "100M/5"
            options.serverMaxDuration = "60"
        }
        return options
    }

    func matches(_ options: Iperf3ServerOptions) -> Bool {
        options == apply(to: options)
    }
}
