import Foundation
import Observation

struct Iperf3BinaryInfo: Equatable, Sendable {
    let resolution: Iperf3BinaryResolution
    var version: String?
    var isLoadingVersion: Bool

    var isAvailable: Bool { resolution.isAvailable }
}

/// Drives iperf3 client tests and a managed foreground server. The binary is always provided by
/// the user (environment variable or custom path); the app never bundles or downloads it.
@MainActor
@Observable
final class Iperf3ViewModel {
    var mode: Iperf3Mode = .client
    var client = Iperf3ClientOptions()
    var server = Iperf3ServerOptions()
    var selectedClientPreset: Iperf3ClientPreset?
    var selectedServerPreset: Iperf3ServerPreset?

    var binary: Iperf3BinaryInfo?
    var isRunning = false
    var isStopping = false
    var runningMode: Iperf3Mode?
    var activePort: Int?
    var startedAt: Date?
    var output = ""
    var summary: Iperf3Summary?
    var summaryMode: Iperf3Mode?
    var latestTestNumber: Int?
    var errorMessage: String?

    @ObservationIgnored private let processBox = Iperf3ProcessBox()
    @ObservationIgnored private var runToken: UUID?
    @ObservationIgnored private var binaryRequestID: UUID?
    @ObservationIgnored private var stopRequested = false

    /// Keeps long-running sessions bounded in memory; the oldest half is dropped when exceeded.
    @ObservationIgnored private let outputLimit = 400_000

    // MARK: Binary resolution

    /// Re-resolves the iperf3 executable and asynchronously reads its version.
    func refreshBinary(customPath: String, environmentVariable: String) async {
        let resolution = Iperf3BinaryResolver.resolve(
            customPath: customPath,
            environmentVariable: environmentVariable
        )
        let knownVersion = binary?.resolution.path == resolution.path ? binary?.version : nil
        let requestID = UUID()
        binaryRequestID = requestID
        binary = Iperf3BinaryInfo(
            resolution: resolution,
            version: knownVersion,
            isLoadingVersion: resolution.isAvailable && knownVersion == nil
        )

        guard let path = resolution.path, knownVersion == nil else { return }
        let result = try? await ProcessRunner.run(executable: path, arguments: ["--version"], timeout: 3)
        guard requestID == binaryRequestID else { return }
        let versionOutput = result.map { $0.stdout.isEmpty ? $0.stderr : $0.stdout } ?? ""
        binary?.version = Iperf3BinaryResolver.version(fromVersionOutput: versionOutput)
        binary?.isLoadingVersion = false
    }

    @discardableResult
    private func ensureBinary(customPath: String, environmentVariable: String) -> String? {
        let resolution = Iperf3BinaryResolver.resolve(
            customPath: customPath,
            environmentVariable: environmentVariable
        )
        if binary?.resolution != resolution {
            let knownVersion = binary?.resolution.path == resolution.path ? binary?.version : nil
            binary = Iperf3BinaryInfo(
                resolution: resolution,
                version: knownVersion,
                isLoadingVersion: false
            )
        }
        guard let path = resolution.path else {
            errorMessage = resolution.localizedFailure
            return nil
        }
        return path
    }

    // MARK: Presets

    /// Fills the client form with a typical scenario and checks the matching advanced options.
    func applyClientPreset(_ preset: Iperf3ClientPreset) {
        guard !isRunning else { return }
        client = preset.apply(to: client)
        selectedClientPreset = preset
    }

    /// Fills the server form with a typical scenario (keeps port, bind and auth settings).
    func applyServerPreset(_ preset: Iperf3ServerPreset) {
        guard !isRunning else { return }
        server = preset.apply(to: server)
        selectedServerPreset = preset
    }

    /// Clears the selected preset once the user edits a scenario-defining field; connection
    /// context edits (host, port, bind, auth) keep the preset selected.
    func clientPresetDidChange() {
        guard let preset = selectedClientPreset, !preset.matches(client) else { return }
        selectedClientPreset = nil
    }

    func serverPresetDidChange() {
        guard let preset = selectedServerPreset, !preset.matches(server) else { return }
        selectedServerPreset = nil
    }

    func resetClientOptions() {
        guard !isRunning else { return }
        client = Iperf3ClientPreset.defaults(preserving: client)
        selectedClientPreset = nil
    }

    func resetServerOptions() {
        guard !isRunning else { return }
        server = Iperf3ServerPreset.defaults(preserving: server)
        selectedServerPreset = nil
    }

    // MARK: Client

    func startClient(customPath: String, environmentVariable: String) {
        guard !isRunning else { return }
        guard let executable = ensureBinary(customPath: customPath, environmentVariable: environmentVariable) else {
            return
        }
        let arguments: [String]
        do {
            arguments = try Iperf3CommandBuilder.clientArguments(client)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let environment = Iperf3CommandBuilder.clientEnvironment(client)
        launch(mode: .client, executable: executable, arguments: arguments, environment: environment, port: nil)
    }

    // MARK: Server

    func startServer(customPath: String, environmentVariable: String) {
        guard !isRunning else { return }
        guard let executable = ensureBinary(customPath: customPath, environmentVariable: environmentVariable) else {
            return
        }
        let arguments: [String]
        do {
            arguments = try Iperf3CommandBuilder.serverArguments(server)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let port = Int(server.port.trimmingCharacters(in: .whitespacesAndNewlines))
        launch(mode: .server, executable: executable, arguments: arguments, environment: nil, port: port)
    }

    // MARK: Lifecycle

    private func launch(
        mode: Iperf3Mode,
        executable: String,
        arguments: [String],
        environment: [String: String]?,
        port: Int?
    ) {
        errorMessage = nil
        output = ""
        summary = nil
        summaryMode = nil
        latestTestNumber = nil
        stopRequested = false
        isStopping = false
        let token = UUID()
        runToken = token
        runningMode = mode
        activePort = port
        startedAt = Date()
        isRunning = true

        do {
            let handle = try ProcessRunner.start(
                executable: executable,
                arguments: arguments,
                environment: environment
            )
            processBox.set(handle)
            Iperf3ProcessRegistry.shared.add(handle)
            Task { [weak self] in
                for await event in handle.events {
                    guard let self, self.runToken == token else { continue }
                    self.receive(event.text, token: token)
                }
                let exitCode = await handle.waitForExit()
                self?.finishRun(token: token, exitCode: exitCode, handle: handle)
            }
        } catch {
            runToken = nil
            runningMode = nil
            activePort = nil
            startedAt = nil
            isRunning = false
            errorMessage = error.localizedDescription
        }
    }

    /// Asks the running client or server to stop. SIGTERM is followed by SIGKILL if it does not exit.
    func stop() {
        guard isRunning, !isStopping else { return }
        stopRequested = true
        isStopping = true
        processBox.terminate()
    }

    func clearOutput() {
        guard !isRunning else { return }
        output = ""
        summary = nil
        summaryMode = nil
        latestTestNumber = nil
        errorMessage = nil
    }

    private func receive(_ text: String, token: UUID) {
        guard token == runToken else { return }
        output += text
        if output.count > outputLimit {
            output = String(output.suffix(outputLimit / 2))
        }
        let currentMode = runningMode ?? mode
        if let parsed = Iperf3OutputParser.summary(from: output, mode: currentMode) {
            summary = parsed
            summaryMode = currentMode
        }
        latestTestNumber = Iperf3OutputParser.latestTestNumber(in: output) ?? latestTestNumber
    }

    private func finishRun(token: UUID, exitCode: Int32, handle: ProcessHandle) {
        guard token == runToken else { return }
        Iperf3ProcessRegistry.shared.remove(handle)
        processBox.clear()

        let finishedMode = runningMode ?? mode
        if let parsed = Iperf3OutputParser.summary(from: output, mode: finishedMode) {
            summary = parsed
            summaryMode = finishedMode
        }
        latestTestNumber = Iperf3OutputParser.latestTestNumber(in: output) ?? latestTestNumber

        if stopRequested {
            errorMessage = nil
        } else if exitCode != 0 {
            errorMessage = Iperf3OutputParser.errorMessage(from: output)
                ?? L("iperf3 已退出（代码 \(exitCode)）", "iperf3 exited with code \(exitCode)")
        } else if finishedMode == .client, summary == nil {
            errorMessage = Iperf3OutputParser.errorMessage(from: output)
        }

        isRunning = false
        isStopping = false
        stopRequested = false
        runningMode = nil
        startedAt = nil
        runToken = nil
    }
}
