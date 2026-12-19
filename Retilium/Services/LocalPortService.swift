import Foundation
import Darwin

struct LocalPortScanResult: Sendable {
    let entries: [LocalPortEntry]
    let scannedAt: Date
    let isPrivileged: Bool
}

enum LocalPortError: LocalizedError {
    case cancelled
    case timeout
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: L("已取消管理员授权", "Administrator authorization was cancelled")
        case .timeout: L("读取端口占用超时，请重试", "Timed out reading port ownership. Please try again.")
        case .commandFailed(let message): L("读取端口占用失败：\(message)", "Failed to read port ownership: \(message)")
        }
    }
}

/// Lists TCP listeners and bound UDP sockets with their owning PID, process and user by parsing
/// structured `lsof -F` output. Optionally runs lsof as root (via the standard macOS authorization
/// prompt) so sockets owned by system daemons are included as well.
enum LocalPortService {
    private static let lsofArguments = ["-nP", "-iTCP", "-iUDP", "-FpRcLPfnT"]
    private static let lsofPath = "/usr/sbin/lsof"

    static func scan(includeSystemProcesses: Bool) async throws -> LocalPortScanResult {
        let output: String
        if includeSystemProcesses {
            let script = "do shell script \"\(lsofPath) -nP -iTCP -iUDP -FpRcLPfnT || true\" with administrator privileges"
            let result: ProcessResult
            do {
                result = try await ProcessRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", script], timeout: 90)
            } catch {
                throw LocalPortError.commandFailed(error.localizedDescription)
            }
            if result.timedOut { throw LocalPortError.timeout }
            if result.exitCode != 0 {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if message.localizedCaseInsensitiveContains("user canceled") || message.localizedCaseInsensitiveContains("-128") {
                    throw LocalPortError.cancelled
                }
                throw LocalPortError.commandFailed(message.isEmpty ? L("osascript 退出码 \(result.exitCode)", "osascript exited with code \(result.exitCode)") : message)
            }
            output = result.stdout
        } else {
            let result: ProcessResult
            do {
                result = try await ProcessRunner.run(executable: lsofPath, arguments: lsofArguments, timeout: 20)
            } catch {
                throw LocalPortError.commandFailed(error.localizedDescription)
            }
            if result.timedOut { throw LocalPortError.timeout }
            // lsof exits with status 1 when no socket matches the selection; that is not an error.
            if result.exitCode != 0 && result.exitCode != 1 {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                throw LocalPortError.commandFailed(message.isEmpty ? L("lsof 退出码 \(result.exitCode)", "lsof exited with code \(result.exitCode)") : message)
            }
            output = result.stdout
        }

        return LocalPortScanResult(
            entries: parseLsof(output, privileged: includeSystemProcesses),
            scannedAt: Date(),
            isPrivileged: includeSystemProcesses
        )
    }

    // MARK: Parsing

    static func parseLsof(_ output: String, privileged: Bool) -> [LocalPortEntry] {
        struct Aggregate {
            var port: Int
            var transport: LocalPortTransport
            var addresses: Set<String>
            var pid: Int32
            var processName: String
            var user: String
            var executablePath: String?
        }

        var aggregates: [String: Aggregate] = [:]
        var pid: Int32?
        var processName = ""
        var user = ""
        var transport: LocalPortTransport?
        var socketName: String?
        var tcpStates: [String] = []

        func finalizeSocket() {
            defer {
                socketName = nil
                tcpStates.removeAll(keepingCapacity: true)
            }
            guard let pid, let transport, let socketName, !socketName.isEmpty else { return }
            // Connected sockets ("local->remote") are not listeners; skip them for both TCP and UDP.
            guard !socketName.contains("->") else { return }
            if transport == .tcp, !tcpStates.contains("ST=LISTEN") { return }
            guard let (host, port) = parseLocalEndpoint(socketName), port > 0 else { return }
            let key = "\(transport.rawValue)-\(port)-\(pid)"
            if var existing = aggregates[key] {
                existing.addresses.insert(host)
                if existing.executablePath == nil { existing.executablePath = executablePath(for: pid) }
                aggregates[key] = existing
            } else {
                aggregates[key] = Aggregate(
                    port: port,
                    transport: transport,
                    addresses: [host],
                    pid: pid,
                    processName: processName.isEmpty ? L("进程 \(pid)", "Process \(pid)") : processName,
                    user: user,
                    executablePath: executablePath(for: pid)
                )
            }
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let field = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            switch field {
            case "p":
                finalizeSocket()
                pid = Int32(value)
                processName = ""
                user = ""
                transport = nil
            case "c":
                processName = value
            case "L":
                user = value
            case "f":
                finalizeSocket()
                transport = nil
            case "P":
                transport = LocalPortTransport(rawValue: value.uppercased())
            case "n":
                socketName = value
            case "T":
                if value.hasPrefix("ST=") { tcpStates.append(value) }
            default:
                break
            }
        }
        finalizeSocket()

        return aggregates.values.map { item in
            LocalPortEntry(
                port: item.port,
                transport: item.transport,
                addresses: item.addresses.sorted(),
                pid: item.pid,
                processName: item.processName,
                user: item.user.isEmpty ? "—" : item.user,
                executablePath: item.executablePath,
                bundleIdentifier: nil,
                isPrivilegedScan: privileged
            )
        }.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            if lhs.transport != rhs.transport { return lhs.transport.rawValue < rhs.transport.rawValue }
            if lhs.processName != rhs.processName { return lhs.processName < rhs.processName }
            return lhs.pid < rhs.pid
        }
    }

    /// Parses lsof socket names such as `*:8080`, `127.0.0.1:3000`, `[::1]:8080`.
    static func parseLocalEndpoint(_ text: String) -> (host: String, port: Int)? {
        if text.hasPrefix("[") {
            guard let closing = text.firstIndex(of: "]") else { return nil }
            let host = String(text[text.index(after: text.startIndex)..<closing])
            let rest = text[text.index(after: closing)...]
            guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()) else { return nil }
            return (host, port)
        }
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let host = String(text[..<colon])
        let portText = String(text[text.index(after: colon)...])
        guard let port = Int(portText) else { return nil }
        return (host.isEmpty ? "*" : host, port)
    }

    static func executablePath(for pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}
