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

// MARK: - Streaming process

struct ProcessStreamEvent: Sendable {
    enum Stream: Sendable {
        case stdout
        case stderr
    }

    let stream: Stream
    let text: String
}

/// A launched long-running process whose output is delivered incrementally through an
/// `AsyncStream`. Useful for tools such as iperf3 that report progress over time.
final class ProcessHandle: @unchecked Sendable {
    let events: AsyncStream<ProcessStreamEvent>

    private let process: Process
    private let continuation: AsyncStream<ProcessStreamEvent>.Continuation
    private let lock = NSLock()
    private var exitCode: Int32?
    private var exitContinuation: CheckedContinuation<Int32, Never>?
    private var terminationRequested = false

    fileprivate init(process: Process) {
        self.process = process
        let (stream, continuation) = AsyncStream.makeStream(
            of: ProcessStreamEvent.self,
            bufferingPolicy: .unbounded
        )
        self.events = stream
        self.continuation = continuation
    }

    var processIdentifier: Int32 { process.processIdentifier }

    /// Sends SIGTERM and escalates to SIGKILL if the process has not exited after a short grace period.
    func terminate() {
        lock.lock()
        let alreadyRequested = terminationRequested
        terminationRequested = true
        lock.unlock()
        guard !alreadyRequested, process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
            // The child is our direct child; if it is still alive after the grace period, force it down.
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
            }
        }
    }

    /// Resolves once the process has exited and all pending output has been delivered to `events`.
    func waitForExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let exitCode {
                lock.unlock()
                continuation.resume(returning: exitCode)
            } else {
                exitContinuation = continuation
                lock.unlock()
            }
        }
    }

    fileprivate func emit(_ event: ProcessStreamEvent) {
        continuation.yield(event)
    }

    fileprivate func finish(exitCode: Int32) {
        continuation.finish()
        lock.lock()
        self.exitCode = exitCode
        let continuation = exitContinuation
        exitContinuation = nil
        lock.unlock()
        continuation?.resume(returning: exitCode)
    }
}

extension ProcessRunner {
    /// Launches a process immediately and returns a handle for streaming output and stopping it.
    /// Unlike `run`, there is no artificial timeout: the caller decides when to terminate it.
    static func start(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil
    ) throws -> ProcessHandle {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                merged[key] = value
            }
            process.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        let handle = ProcessHandle(process: process)
        do {
            try process.run()
        } catch {
            throw ProcessRunnerError.launchFailed(error.localizedDescription)
        }

        let readers = DispatchGroup()
        let queue = DispatchQueue(
            label: "me.whynbnb.retilium.processstream",
            qos: .userInitiated,
            attributes: .concurrent
        )
        let outDrainer = PipeDrainer(handle: outPipe.fileHandleForReading, stream: .stdout, group: readers, processHandle: handle)
        let errDrainer = PipeDrainer(handle: errPipe.fileHandleForReading, stream: .stderr, group: readers, processHandle: handle)
        queue.async { outDrainer.run() }
        queue.async { errDrainer.run() }

        let waiter = ProcessCompletionWaiter(process: process, readers: readers, handle: handle)
        DispatchQueue.global(qos: .userInitiated).async { waiter.run() }
        return handle
    }
}

private final class PipeDrainer: @unchecked Sendable {
    private let handle: FileHandle
    private let stream: ProcessStreamEvent.Stream
    private let group: DispatchGroup
    private let processHandle: ProcessHandle

    init(handle: FileHandle, stream: ProcessStreamEvent.Stream, group: DispatchGroup, processHandle: ProcessHandle) {
        self.handle = handle
        self.stream = stream
        self.group = group
        self.processHandle = processHandle
        group.enter()
    }

    func run() {
        defer { group.leave() }
        while true {
            let data = handle.availableData
            if data.isEmpty { break }
            let text = String(decoding: data, as: UTF8.self)
            processHandle.emit(ProcessStreamEvent(stream: stream, text: text))
        }
    }
}

private final class ProcessCompletionWaiter: @unchecked Sendable {
    private let process: Process
    private let readers: DispatchGroup
    private let handle: ProcessHandle

    init(process: Process, readers: DispatchGroup, handle: ProcessHandle) {
        self.process = process
        self.readers = readers
        self.handle = handle
    }

    func run() {
        process.waitUntilExit()
        // Wait for the pipe readers to reach EOF so every chunk is yielded before finishing the stream.
        readers.wait()
        handle.finish(exitCode: process.terminationStatus)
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
