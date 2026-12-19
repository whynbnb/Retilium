import Foundation

struct ProcessResult: Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int32
    let timedOut: Bool
}

enum ProcessRunnerError: LocalizedError {
    case launchFailed(String)
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message): L("无法启动系统命令：\(message)", "Unable to launch system command: \(message)")
        case .timedOut(let executable): L("系统命令执行超时：\(executable)", "System command timed out: \(executable)")
        }
    }
}

enum ProcessRunner {
    /// Runs a short-lived command line tool without blocking the caller's actor.
    /// Output is drained continuously so large results (such as `lsof`) cannot deadlock on a full pipe.
    static func run(executable: String, arguments: [String], timeout: TimeInterval = 15) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let run = ProcessRun(executable: executable, arguments: arguments, timeout: timeout)
                do {
                    let result = try run.execute()
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

private final class ProcessRun: @unchecked Sendable {
    private let executable: String
    private let arguments: [String]
    private let timeout: TimeInterval
    private let lock = NSLock()
    private var outData = Data()
    private var errData = Data()
    private var didTimeOut = false

    init(executable: String, arguments: [String], timeout: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.timeout = timeout
    }

    func execute() throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        outPipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            lock.lock()
            outData.append(data)
            lock.unlock()
        }
        errPipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            lock.lock()
            errData.append(data)
            lock.unlock()
        }

        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw ProcessRunnerError.launchFailed(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            usleep(12_000)
        }
        if process.isRunning {
            lock.lock()
            didTimeOut = true
            lock.unlock()
            process.terminate()
            let grace = Date().addingTimeInterval(1.0)
            while process.isRunning && Date() < grace {
                usleep(12_000)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()

        // Drain whatever is left and detach the handlers.
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        let outTail = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errTail = errPipe.fileHandleForReading.readDataToEndOfFile()
        lock.lock()
        outData.append(outTail)
        errData.append(errTail)
        let out = outData
        let err = errData
        let timedOut = didTimeOut
        lock.unlock()

        return ProcessResult(
            stdout: String(decoding: out, as: UTF8.self),
            stderr: String(decoding: err, as: UTF8.self),
            exitCode: process.terminationStatus,
            timedOut: timedOut
        )
    }
}

// MARK: - sysctl helpers

enum Sysctl {
    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func int64(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    static func int32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    static func uint64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    static func bootDate() -> Date? {
        var value = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &value, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(value.tv_sec) + TimeInterval(value.tv_usec) / 1_000_000)
    }
}

// MARK: - File descriptor budget

enum ResourceLimits {
    /// Scanners keep several hundred non-blocking sockets in flight. GUI apps often inherit a
    /// conservative soft limit, so raise it (up to the hard limit) once at launch.
    static func raiseOpenFileLimit(target: UInt64 = 65_536) {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return }
        let desired = min(target, limit.rlim_max)
        if limit.rlim_cur < desired {
            limit.rlim_cur = desired
            setrlimit(RLIMIT_NOFILE, &limit)
        }
    }
}
