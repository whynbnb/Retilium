import Foundation
import Observation

enum NetworkTool: String, CaseIterable, Identifiable, Sendable {
    case ping
    case traceroute
    case dns
    case portCheck
    case subnet
    case iperf3

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ping: "Ping"
        case .traceroute: L("路由追踪", "Traceroute")
        case .dns: "DNS"
        case .portCheck: L("端口检测", "Port Check")
        case .subnet: L("子网计算", "Subnet")
        case .iperf3: "iperf3"
        }
    }

    var symbol: String {
        switch self {
        case .ping: "wave.3.right"
        case .traceroute: "point.topleft.down.to.point.bottomright.curvepath"
        case .dns: "magnifyingglass.circle"
        case .portCheck: "cable.connector"
        case .subnet: "square.grid.3x3"
        case .iperf3: "speedometer"
        }
    }
}

enum PortProbeState: Equatable, Sendable {
    case reachable(latencyMS: Double)
    case unreachable
}

@MainActor
@Observable
final class NetworkToolsViewModel {
    var selectedTool: NetworkTool = .ping

    // Ping
    var pingHost = ""
    var pingCount = 4
    var pingIsRunning = false
    var pingOutput = ""
    var pingStatistics: PingStatistics?
    var pingError: String?

    // Traceroute
    var traceHost = ""
    var traceMaxHops = 16
    var traceIsRunning = false
    var traceOutput = ""
    var traceError: String?
    var traceElapsed: TimeInterval?

    // DNS
    var dnsName = ""
    var dnsType: DNSRecordType = .a
    var dnsServer = ""
    var dnsIsRunning = false
    var dnsHasRun = false
    var dnsAnswers: [String] = []
    var dnsError: String?
    var dnsResolvedType: DNSRecordType?
    var dnsElapsedMS: Double?

    // Remote port probe
    var probeHost = ""
    var probePort = "443"
    var probeIsRunning = false
    var probeStatus: PortProbeState?
    var probeError: String?
    var probeElapsedMS: Double?
    var probeLastTarget: String?
    var probeLastPort: Int?

    // Subnet calculator (computed live from the input field)
    var subnetInput = ""
    var subnetResult: SubnetCalculation? { SubnetCalculator.parse(subnetInput) }

    @ObservationIgnored private var pingTask: Task<Void, Never>?
    @ObservationIgnored private var traceTask: Task<Void, Never>?
    @ObservationIgnored private var dnsTask: Task<Void, Never>?
    @ObservationIgnored private var probeTask: Task<Void, Never>?

    // MARK: Ping

    func runPing() {
        guard !pingIsRunning else { return }
        guard let host = NetworkToolsService.sanitizeHost(pingHost) else {
            pingError = L("请输入有效的主机名或 IP 地址", "Enter a valid hostname or IP address")
            return
        }
        pingHost = host
        pingIsRunning = true
        pingError = nil
        pingOutput = ""
        pingStatistics = nil
        let count = min(max(pingCount, 1), 20)
        let args = PingOutput.arguments(host: host, count: count)
        pingTask = Task { [weak self] in
            var output = ""
            var stats: PingStatistics?
            var errorMessage: String?
            do {
                let result = try await ProcessRunner.run(executable: "/sbin/ping", arguments: args, timeout: Double(count) + 8)
                output = result.stdout.isEmpty ? result.stderr : result.stdout
                if let parsed = PingOutput.parse(result.stdout) {
                    stats = parsed
                    if result.timedOut { errorMessage = L("Ping 未在限定时间内完成", "Ping did not finish in time") }
                } else if result.timedOut {
                    errorMessage = L("Ping 超时", "Ping timed out")
                } else {
                    let text = result.stderr.isEmpty ? result.stdout : result.stderr
                    errorMessage = Self.firstLine(text) ?? L("Ping 失败", "Ping failed")
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            guard !Task.isCancelled, let self else { return }
            self.pingOutput = output
            self.pingStatistics = stats
            self.pingError = errorMessage
            self.pingIsRunning = false
        }
    }

    // MARK: Traceroute

    func runTraceroute() {
        guard !traceIsRunning else { return }
        guard let host = NetworkToolsService.sanitizeHost(traceHost) else {
            traceError = L("请输入有效的主机名或 IP 地址", "Enter a valid hostname or IP address")
            return
        }
        traceHost = host
        traceIsRunning = true
        traceError = nil
        traceOutput = ""
        traceElapsed = nil
        let hops = min(max(traceMaxHops, 1), 30)
        let args = TracerouteOutput.arguments(host: host, maxHops: hops)
        traceTask = Task { [weak self] in
            var output = ""
            var elapsed: TimeInterval?
            var errorMessage: String?
            let started = Date()
            do {
                let result = try await ProcessRunner.run(executable: "/usr/sbin/traceroute", arguments: args, timeout: Double(hops) + 8)
                elapsed = Date().timeIntervalSince(started)
                output = result.stdout
                if result.timedOut {
                    errorMessage = L("路由追踪超时，已显示已完成的部分", "Traceroute timed out; partial results are shown")
                } else if result.exitCode != 0, output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    errorMessage = Self.firstLine(result.stderr) ?? L("路由追踪失败", "Traceroute failed")
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            guard !Task.isCancelled, let self else { return }
            self.traceOutput = output
            self.traceElapsed = elapsed
            self.traceError = errorMessage
            self.traceIsRunning = false
        }
    }

    // MARK: DNS lookup

    func runDNSLookup() {
        guard !dnsIsRunning else { return }
        guard let args = DNSQuery.arguments(host: dnsName, type: dnsType, server: dnsServer) else {
            if NetworkToolsService.sanitizeHost(dnsName) == nil {
                dnsError = L("请输入有效的域名或 IP 地址", "Enter a valid domain name or IP address")
            } else {
                dnsError = L("DNS 服务器格式无效，请输入 IP 或主机名", "Invalid DNS server; enter an IP address or hostname")
            }
            return
        }
        dnsName = dnsName.trimmingCharacters(in: .whitespacesAndNewlines)
        dnsServer = dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedType = dnsType
        dnsIsRunning = true
        dnsHasRun = false
        dnsError = nil
        dnsAnswers = []
        dnsElapsedMS = nil
        dnsResolvedType = resolvedType
        let started = Date()
        dnsTask = Task { [weak self] in
            var answers: [String] = []
            var errorMessage: String?
            var elapsed: Double?
            do {
                let result = try await ProcessRunner.run(executable: "/usr/bin/dig", arguments: args, timeout: 8)
                elapsed = Date().timeIntervalSince(started) * 1000
                let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if result.timedOut {
                    errorMessage = L("DNS 查询超时", "DNS lookup timed out")
                } else if result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !stderr.isEmpty {
                    errorMessage = Self.firstLine(stderr) ?? L("DNS 查询失败", "DNS lookup failed")
                } else {
                    answers = DNSQuery.parseAnswers(result.stdout)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            guard !Task.isCancelled, let self else { return }
            self.dnsAnswers = answers
            self.dnsElapsedMS = elapsed
            self.dnsError = errorMessage
            self.dnsHasRun = true
            self.dnsIsRunning = false
        }
    }

    // MARK: Remote TCP port probe

    func runPortProbe() {
        guard !probeIsRunning else { return }
        guard let host = NetworkToolsService.sanitizeHost(probeHost) else {
            probeError = L("请输入有效的主机名或 IP 地址", "Enter a valid hostname or IP address")
            probeStatus = nil
            return
        }
        let portText = probePort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(portText), (1...65535).contains(port) else {
            probeError = L("端口必须是 1–65535 之间的数字", "Port must be a number between 1 and 65535")
            probeStatus = nil
            return
        }
        probeHost = host
        probePort = String(port)
        probeIsRunning = true
        probeError = nil
        probeStatus = nil
        probeElapsedMS = nil
        probeLastTarget = host
        probeLastPort = port
        let started = Date()
        probeTask = Task { [weak self] in
            let result = await TCPPortProbe.check(host: host, port: port, timeout: 3)
            let elapsed = Date().timeIntervalSince(started) * 1000
            guard !Task.isCancelled, let self else { return }
            switch result {
            case .reachable(let latency):
                self.probeStatus = .reachable(latencyMS: latency)
            case .unreachable:
                self.probeStatus = .unreachable
            }
            self.probeElapsedMS = elapsed
            self.probeIsRunning = false
        }
    }

    private static func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty })
    }
}
