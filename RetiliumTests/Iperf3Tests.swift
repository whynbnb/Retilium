import XCTest
import Darwin
@testable import Retilium

final class Iperf3Tests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.apply(.chinese)
    }

    override func tearDown() {
        L10n.apply(.chinese)
        super.tearDown()
    }

    // MARK: Helpers

    private func makeTemporaryDirectory(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RetiliumIperf3-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func makeExecutable(in directory: URL, name: String = "iperf3", script: String = "#!/bin/sh\necho iperf 3.22.2\n") throws -> String {
        let url = directory.appendingPathComponent(name)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    // MARK: Binary resolution

    func testBinaryResolutionOrderAndFallbacks() throws {
        let root = try makeTemporaryDirectory("binary")
        defer { try? FileManager.default.removeItem(at: root) }
        let customDir = root.appendingPathComponent("custom")
        let envDir = root.appendingPathComponent("env")
        let otherEnvDir = root.appendingPathComponent("other-env")
        let pathDir = root.appendingPathComponent("path")
        let fallbackDir = root.appendingPathComponent("fallback")
        let emptyDir = root.appendingPathComponent("empty")
        for dir in [customDir, envDir, otherEnvDir, pathDir, fallbackDir, emptyDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let customBinary = try makeExecutable(in: customDir)
        let envBinary = try makeExecutable(in: envDir)
        let otherEnvBinary = try makeExecutable(in: otherEnvDir)
        let pathBinary = try makeExecutable(in: pathDir)
        let fallbackBinary = try makeExecutable(in: fallbackDir)

        // 1. Custom path wins over the environment variable and search paths.
        let custom = Iperf3BinaryResolver.resolve(
            customPath: "  \(customBinary)  ",
            environmentVariable: "IPERF3",
            environment: ["IPERF3": envBinary, "PATH": pathDir.path],
            pathDirectories: [pathDir.path],
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertEqual(custom.path, customBinary)
        XCTAssertEqual(custom.source, .customPath)
        XCTAssertTrue(custom.isAvailable)
        XCTAssertNil(custom.localizedFailure)
        XCTAssertEqual(custom.sourceLabel, "自定义路径")

        // 2. A directory custom path resolves to the iperf3 inside it.
        let directoryCustom = Iperf3BinaryResolver.resolve(
            customPath: customDir.path,
            environmentVariable: "IPERF3",
            environment: ["IPERF3": envBinary],
            pathDirectories: [],
            fallbackDirectories: []
        )
        XCTAssertEqual(directoryCustom.path, customBinary)
        XCTAssertEqual(directoryCustom.source, .customPath)

        // 3. A broken custom path is reported and never silently falls back.
        let brokenCustom = Iperf3BinaryResolver.resolve(
            customPath: root.appendingPathComponent("missing-iperf3").path,
            environmentVariable: "IPERF3",
            environment: ["IPERF3": envBinary],
            pathDirectories: [pathDir.path],
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertFalse(brokenCustom.isAvailable)
        XCTAssertNil(brokenCustom.path)
        XCTAssertEqual(brokenCustom.failure, .customPathNotExecutable(root.appendingPathComponent("missing-iperf3").path))
        XCTAssertTrue(brokenCustom.localizedFailure?.contains("不可执行") ?? false)

        // 4. Default environment variable `IPERF3`.
        let fromEnvironment = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "",
            environment: ["IPERF3": envBinary, "PATH": pathDir.path],
            pathDirectories: [pathDir.path],
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertEqual(fromEnvironment.path, envBinary)
        XCTAssertEqual(fromEnvironment.source, .environmentVariable("IPERF3"))

        // 5. A custom environment variable name is honoured.
        let customVariable = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "  MY_IPERF  ",
            environment: ["MY_IPERF": otherEnvBinary, "IPERF3": envBinary],
            pathDirectories: [],
            fallbackDirectories: []
        )
        XCTAssertEqual(customVariable.path, otherEnvBinary)
        XCTAssertEqual(customVariable.source, .environmentVariable("MY_IPERF"))

        // 6. An invalid environment variable name fails explicitly.
        let invalidName = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "BAD-NAME",
            environment: [:],
            pathDirectories: [],
            fallbackDirectories: []
        )
        XCTAssertEqual(invalidName.failure, .invalidEnvironmentVariableName("BAD-NAME"))

        // 7. A broken environment variable path is reported and does not fall back to PATH.
        let brokenEnvironment = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "IPERF3",
            environment: ["IPERF3": root.appendingPathComponent("nope").path, "PATH": pathDir.path],
            pathDirectories: [pathDir.path],
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertEqual(brokenEnvironment.failure?.isEnvironmentVariableNotExecutable("IPERF3"), true)
        XCTAssertNil(brokenEnvironment.path)

        // 8. PATH search runs when the environment variable is unset.
        let fromPath = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "IPERF3",
            environment: ["PATH": "\(emptyDir.path):\(pathDir.path)"],
            pathDirectories: nil,
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertEqual(fromPath.path, pathBinary)
        XCTAssertEqual(fromPath.source, .searchPath)

        // 9. Common install folders are searched after PATH.
        let fromFallback = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "IPERF3",
            environment: ["PATH": emptyDir.path],
            pathDirectories: nil,
            fallbackDirectories: [fallbackDir.path]
        )
        XCTAssertEqual(fromFallback.path, fallbackBinary)
        XCTAssertEqual(fromFallback.source, .searchPath)

        // 10. Nothing found.
        let missing = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "IPERF3",
            environment: ["PATH": emptyDir.path],
            pathDirectories: nil,
            fallbackDirectories: []
        )
        XCTAssertFalse(missing.isAvailable)
        XCTAssertEqual(missing.failure, .notFound)
        XCTAssertTrue(missing.localizedFailure?.contains("iperf3") ?? false)

        // 11. Non-executable files are rejected.
        let plainFile = root.appendingPathComponent("plain-iperf3")
        try Data("not executable".utf8).write(to: plainFile)
        let nonExecutable = Iperf3BinaryResolver.resolve(
            customPath: plainFile.path,
            environmentVariable: "IPERF3",
            environment: [:],
            pathDirectories: [],
            fallbackDirectories: []
        )
        XCTAssertFalse(nonExecutable.isAvailable)
        XCTAssertNotNil(nonExecutable.failure)
    }

    func testBinaryHelpersAndVersionParsing() {
        XCTAssertTrue(Iperf3BinaryResolver.isValidEnvironmentVariableName("IPERF3"))
        XCTAssertTrue(Iperf3BinaryResolver.isValidEnvironmentVariableName("_MY_IPERF_2"))
        XCTAssertFalse(Iperf3BinaryResolver.isValidEnvironmentVariableName(""))
        XCTAssertFalse(Iperf3BinaryResolver.isValidEnvironmentVariableName("2IPERF"))
        XCTAssertFalse(Iperf3BinaryResolver.isValidEnvironmentVariableName("IPERF-3"))
        XCTAssertFalse(Iperf3BinaryResolver.isValidEnvironmentVariableName("IPERF 3"))
        XCTAssertEqual(Iperf3BinaryResolver.expandPath("/tmp/iperf3"), "/tmp/iperf3")

        XCTAssertEqual(
            Iperf3BinaryResolver.version(fromVersionOutput: "iperf 3.22.2 (cJSON 1.7.15)\nDarwin Mac-mini"),
            "3.22.2"
        )
        XCTAssertEqual(Iperf3BinaryResolver.version(fromVersionOutput: "iperf 3.17\n"), "3.17")
        XCTAssertNil(Iperf3BinaryResolver.version(fromVersionOutput: "not iperf"))
        XCTAssertNil(Iperf3BinaryResolver.version(fromVersionOutput: ""))
    }

    // MARK: Settings

    @MainActor
    func testIperf3SettingsDefaultsAndPersistence() {
        let suiteName = "RetiliumTests-iperf3-settings-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Unable to create an isolated UserDefaults suite")
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            L10n.apply(.chinese)
        }

        let fresh = AppSettings(defaults: defaults)
        XCTAssertEqual(fresh.iperf3EnvironmentVariable, "IPERF3")
        XCTAssertEqual(fresh.iperf3CustomPath, "")

        fresh.iperf3EnvironmentVariable = "MY_IPERF"
        fresh.iperf3CustomPath = "/opt/homebrew/bin/iperf3"
        XCTAssertEqual(defaults.string(forKey: "settings.iperf3.environmentVariable"), "MY_IPERF")
        XCTAssertEqual(defaults.string(forKey: "settings.iperf3.customPath"), "/opt/homebrew/bin/iperf3")

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.iperf3EnvironmentVariable, "MY_IPERF")
        XCTAssertEqual(reloaded.iperf3CustomPath, "/opt/homebrew/bin/iperf3")

        // A blank stored variable name falls back to the default `IPERF3`.
        reloaded.iperf3EnvironmentVariable = "   "
        let blankReload = AppSettings(defaults: defaults)
        XCTAssertEqual(blankReload.iperf3EnvironmentVariable, "IPERF3")
        XCTAssertEqual(blankReload.iperf3CustomPath, "/opt/homebrew/bin/iperf3")
    }

    // MARK: Command builder

    func testClientArgumentsDefaultsAndAllOptions() throws {
        let defaults = {
            var options = Iperf3ClientOptions()
            options.host = " 192.168.31.1 "
            return options
        }()
        XCTAssertEqual(
            try Iperf3CommandBuilder.clientArguments(defaults),
            ["-c", "192.168.31.1", "-p", "5201", "-t", "10", "--forceflush"]
        )
        XCTAssertTrue(Iperf3CommandBuilder.clientEnvironment(defaults).isEmpty)

        var options = Iperf3ClientOptions()
        options.host = "example.com"
        options.port = "5301"
        options.proto = .udp
        options.direction = .bidirectional
        options.stopCondition = .bytes
        options.byteCount = "100M"
        options.parallel = "4"
        options.bitrate = "250M/10"
        options.omitSeconds = "2"
        options.length = "1400"
        options.windowSize = "1M"
        options.reportFormat = .mbytes
        options.reportInterval = "2"
        options.pidFile = "/tmp/iperf3-client.pid"
        options.debugLevel = .level2
        options.ipVersion = .ipv6
        options.bindAddress = "fe80::1%en0"
        options.bindDevice = "en0"
        options.tos = "0x34"
        options.dscp = "EF"
        options.clientPort = "5400"
        options.connectTimeout = "1500"
        options.rcvTimeout = "30000"
        options.pacingTimer = "1000"
        options.getServerOutput = true
        options.verbose = true
        options.timestamps = true
        options.timestampFormat = "%H:%M:%S"
        options.udpCounters64 = true
        options.repeatingPayload = true
        options.skipRxCopy = true
        options.dontFragment = true
        options.title = "bench 1"
        options.extraData = "hello"
        options.username = "alice"
        options.password = "s3cret!"
        options.rsaPublicKeyPath = "/tmp/iperf3-test-key.pub"

        XCTAssertEqual(
            try Iperf3CommandBuilder.clientArguments(options),
            [
                "-c", "example.com", "-p", "5301", "-u", "--bidir", "-n", "100M", "-P", "4",
                "-b", "250M/10", "-O", "2", "-l", "1400", "-w", "1M", "-6",
                "-B", "fe80::1%en0", "--bind-dev", "en0", "-f", "M", "-i", "2", "-I", "/tmp/iperf3-client.pid",
                "-S", "0x34", "--dscp", "ef", "--cport", "5400",
                "--connect-timeout", "1500", "--rcv-timeout", "30000", "--pacing-timer", "1000",
                "--get-server-output", "-V", "--debug=2", "--timestamps=%H:%M:%S",
                "--udp-counters-64bit", "--repeating-payload", "--skip-rx-copy", "--dont-fragment",
                "-T", "bench 1", "--extra-data", "hello",
                "--username", "alice", "--rsa-public-key-path", "/tmp/iperf3-test-key.pub",
                "--forceflush"
            ]
        )
        XCTAssertEqual(Iperf3CommandBuilder.clientEnvironment(options), ["IPERF3_PASSWORD": "s3cret!"])
        XCTAssertFalse(try Iperf3CommandBuilder.clientArguments(options).contains("s3cret!"))

        // TCP-specific flags are emitted for TCP but ignored for UDP; UDP-only flags are TCP-silent.
        var tcp = Iperf3ClientOptions()
        tcp.host = "10.0.0.1"
        tcp.proto = .tcp
        tcp.direction = .reverse
        tcp.stopCondition = .blocks
        tcp.blockCount = "1000"
        tcp.parallel = "1"
        tcp.mss = "1400"
        tcp.noDelay = true
        tcp.zerocopy = true
        tcp.ipVersion = .ipv4
        tcp.reportFormat = .gbits
        tcp.filePath = "/tmp/send.bin"
        tcp.udpCounters64 = true
        tcp.repeatingPayload = true
        tcp.skipRxCopy = true
        tcp.timestamps = false
        tcp.timestampFormat = "%H:%M:%S"
        XCTAssertEqual(
            try Iperf3CommandBuilder.clientArguments(tcp),
            [
                "-c", "10.0.0.1", "-p", "5201", "-R", "-k", "1000",
                "-M", "1400", "-N", "-Z", "-4", "-f", "g", "-F", "/tmp/send.bin", "--forceflush"
            ]
        )
        XCTAssertEqual(try Iperf3CommandBuilder.clientArguments({
            var plainTimestamps = Iperf3ClientOptions()
            plainTimestamps.host = "10.0.0.1"
            plainTimestamps.timestamps = true
            return plainTimestamps
        }()).contains("--timestamps"), true)
    }

    func testServerArgumentsDefaultsAndAllOptions() throws {
        let defaults = Iperf3ServerOptions()
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(defaults),
            ["-s", "-p", "5201", "--forceflush"]
        )

        var options = Iperf3ServerOptions()
        options.port = "6000"
        options.oneOff = true
        options.ipVersion = .ipv4
        options.bindAddress = "0.0.0.0"
        options.bindDevice = "en0"
        options.reportFormat = .mbits
        options.reportInterval = "0"
        options.pidFile = "/tmp/iperf3-server.pid"
        options.debugLevel = .standard
        options.verbose = true
        options.timestamps = true
        options.timestampFormat = "%H:%M:%S"
        options.rcvTimeout = "30000"
        options.serverBitrateLimit = "100M/5"
        options.idleTimeout = "60"
        options.serverMaxDuration = "120"
        options.filePath = "/tmp/recv.bin"
        options.rsaPrivateKeyPath = "/tmp/key.pem"
        options.authorizedUsersPath = "/tmp/users.csv"
        options.timeSkewThreshold = "10"
        options.usePKCS1Padding = true
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(options),
            [
                "-s", "-p", "6000", "-1", "-4", "-B", "0.0.0.0", "--bind-dev", "en0",
                "-f", "m", "-i", "0", "-I", "/tmp/iperf3-server.pid", "-V", "-d", "--timestamps=%H:%M:%S", "--rcv-timeout", "30000",
                "--server-bitrate-limit", "100M/5", "--idle-timeout", "60", "--server-max-duration", "120",
                "-F", "/tmp/recv.bin", "--rsa-private-key-path", "/tmp/key.pem",
                "--authorized-users-path", "/tmp/users.csv", "--time-skew-threshold", "10",
                "--use-pkcs1-padding", "--forceflush"
            ]
        )

        var plainTimestamps = Iperf3ServerOptions()
        plainTimestamps.timestamps = true
        plainTimestamps.ipVersion = .ipv6
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(plainTimestamps),
            ["-s", "-p", "5201", "-6", "--timestamps", "--forceflush"]
        )
    }

    func testCommandValidation() {
        func clientError(_ configure: (inout Iperf3ClientOptions) -> Void) -> String? {
            var options = Iperf3ClientOptions()
            options.host = "example.com"
            configure(&options)
            do {
                _ = try Iperf3CommandBuilder.clientArguments(options)
                return nil
            } catch {
                return error.localizedDescription
            }
        }
        func serverError(_ configure: (inout Iperf3ServerOptions) -> Void) -> String? {
            var options = Iperf3ServerOptions()
            configure(&options)
            do {
                _ = try Iperf3CommandBuilder.serverArguments(options)
                return nil
            } catch {
                return error.localizedDescription
            }
        }

        // Hosts and ports.
        XCTAssertNotNil(clientError { $0.host = "" })
        XCTAssertNotNil(clientError { $0.host = "bad host" })
        XCTAssertNotNil(clientError { $0.host = "-c" })
        XCTAssertNotNil(clientError { $0.port = "0" })
        XCTAssertNotNil(clientError { $0.port = "65536" })
        XCTAssertNotNil(clientError { $0.port = "abc" })
        XCTAssertNil(clientError { $0.bindAddress = "fe80::1%en0" })
        XCTAssertNotNil(clientError { $0.bindAddress = "-x" })
        XCTAssertNil(clientError { $0.bindDevice = "en0" })
        XCTAssertNotNil(clientError { $0.bindDevice = "bad device" })
        XCTAssertNotNil(clientError { $0.bindDevice = "-en0" })

        // Stopping conditions and unit values.
        XCTAssertNotNil(clientError { $0.timeSeconds = "0" })
        XCTAssertNotNil(clientError { $0.timeSeconds = "86401" })
        XCTAssertNotNil(clientError { $0.stopCondition = .bytes; $0.byteCount = "" })
        XCTAssertNotNil(clientError { $0.stopCondition = .blocks; $0.blockCount = "" })
        XCTAssertNotNil(clientError { $0.stopCondition = .bytes; $0.byteCount = "100MB" })
        XCTAssertNil(clientError { $0.stopCondition = .bytes; $0.byteCount = "1.5G" })
        XCTAssertNotNil(clientError { $0.parallel = "0" })
        XCTAssertNotNil(clientError { $0.parallel = "129" })
        XCTAssertNil(clientError { $0.parallel = "128" })
        XCTAssertNotNil(clientError { $0.bitrate = "fast" })
        XCTAssertNotNil(clientError { $0.bitrate = "100M/" })
        XCTAssertNil(clientError { $0.bitrate = "100M/5" })
        XCTAssertNotNil(clientError { $0.length = "1X" })
        XCTAssertNotNil(clientError { $0.windowSize = "-1M" })
        XCTAssertNotNil(clientError { $0.mss = "0" })
        XCTAssertNotNil(clientError { $0.omitSeconds = "-1" })
        XCTAssertNil(clientError { $0.omitSeconds = "0" })
        XCTAssertNotNil(clientError { $0.reportInterval = "3601" })
        XCTAssertNil(clientError { $0.reportInterval = "0" })

        // TOS / DSCP / timeouts.
        XCTAssertNil(clientError { $0.tos = "064" })
        XCTAssertNil(clientError { $0.tos = "0x34" })
        XCTAssertNil(clientError { $0.tos = "255" })
        XCTAssertNotNil(clientError { $0.tos = "256" })
        XCTAssertNotNil(clientError { $0.tos = "0x100" })
        XCTAssertNotNil(clientError { $0.tos = "09" })
        XCTAssertNil(clientError { $0.dscp = "cs7" })
        XCTAssertNil(clientError { $0.dscp = "46" })
        XCTAssertNotNil(clientError { $0.dscp = "64" })
        XCTAssertNotNil(clientError { $0.dscp = "nope" })
        XCTAssertNotNil(clientError { $0.connectTimeout = "0" })
        XCTAssertNotNil(clientError { $0.rcvTimeout = "0" })
        XCTAssertNotNil(clientError { $0.clientPort = "70000" })
        XCTAssertNotNil(clientError { $0.pacingTimer = "10000001" })

        // Text and path fields.
        XCTAssertNotNil(clientError { $0.title = "-title" })
        XCTAssertNotNil(clientError { $0.title = "line\nbreak" })
        XCTAssertNotNil(clientError { $0.extraData = "line\rbreak" })
        XCTAssertNotNil(clientError { $0.timestamps = true; $0.timestampFormat = "bad\nformat" })
        XCTAssertNotNil(clientError { $0.proto = .udp; $0.filePath = "/tmp/file" })
        XCTAssertNil(clientError { $0.proto = .tcp; $0.filePath = "/tmp/file" })
        XCTAssertNotNil(clientError { $0.filePath = "-file" })
        XCTAssertNotNil(clientError { $0.pidFile = "-pid" })
        XCTAssertNil(clientError { $0.pidFile = "/tmp/iperf3.pid" })
        XCTAssertNil(clientError { $0.debugLevel = .standard })
        XCTAssertNil(clientError { $0.debugLevel = .level4 })

        // Authentication: username needs a password and vice versa; password must be clean.
        XCTAssertNotNil(clientError { $0.username = "alice" })
        XCTAssertNotNil(clientError { $0.password = "secret" })
        XCTAssertNotNil(clientError { $0.username = "alice"; $0.password = "line\nbreak" })
        XCTAssertNil(clientError { $0.username = "alice"; $0.password = "secret" })
        XCTAssertNotNil(clientError { $0.username = "two words"; $0.password = "secret" })
        XCTAssertNotNil(clientError { $0.rsaPublicKeyPath = "-key" })

        // Server validation.
        XCTAssertNotNil(serverError { $0.port = "0" })
        XCTAssertNotNil(serverError { $0.port = "abc" })
        XCTAssertNotNil(serverError { $0.serverBitrateLimit = "fast" })
        XCTAssertNil(serverError { $0.serverBitrateLimit = "100M/5" })
        XCTAssertNotNil(serverError { $0.idleTimeout = "0" })
        XCTAssertNotNil(serverError { $0.serverMaxDuration = "0" })
        XCTAssertNotNil(serverError { $0.timeSkewThreshold = "-1" })
        XCTAssertNotNil(serverError { $0.reportInterval = "3601" })
        XCTAssertNotNil(serverError { $0.rsaPrivateKeyPath = "-key" })
        XCTAssertNotNil(serverError { $0.authorizedUsersPath = "line\nbreak" })
        XCTAssertNotNil(serverError { $0.filePath = "-file" })
        XCTAssertNotNil(serverError { $0.pidFile = "-pid" })
        XCTAssertNotNil(serverError { $0.bindAddress = "bad host" })
        XCTAssertNotNil(serverError { $0.bindDevice = "bad device" })
        XCTAssertNotNil(serverError { $0.timestamps = true; $0.timestampFormat = "bad\nformat" })
    }

    // MARK: Output parser

    func testTCPOutputParsing() throws {
        let output = """
        Connecting to host 127.0.0.1, port 5299
        [  4] local 127.0.0.1 port 56811 connected to 127.0.0.1 port 5299
        [ ID] Interval           Transfer     Bitrate         Retr  Cwnd
        [  4]   0.00-1.00   sec  14.4 GBytes   123 Gbits/sec    0   4.00 MBytes       
        [  4]   1.00-2.01   sec  13.7 GBytes   118 Gbits/sec    0   4.00 MBytes       
        - - - - - - - - - - - - - - - - - - - - - - - - -
        [ ID] Interval           Transfer     Bitrate         Retr
        [  4]   0.00-2.01   sec  28.1 GBytes   120 Gbits/sec    0            sender
        [  4]   0.00-2.01   sec  28.1 GBytes   120 Gbits/sec                  receiver

        iperf Done.
        """
        let summary = try XCTUnwrap(Iperf3OutputParser.summary(from: output, mode: .client))
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertFalse(summary.isUDP)
        XCTAssertFalse(summary.isBidirectional)

        let sender = summary.rows[0]
        XCTAssertEqual(sender.role, .sender)
        XCTAssertEqual(sender.roleLabel, "发送端")
        XCTAssertEqual(sender.streamID, "4")
        XCTAssertNil(sender.roleTag)
        XCTAssertEqual(sender.transferText, "28.1 GBytes")
        XCTAssertEqual(sender.bitrateText, "120 Gbits/sec")
        XCTAssertEqual(sender.retransmits, 0)
        XCTAssertEqual(sender.startSeconds, 0.0, accuracy: 0.0001)
        XCTAssertEqual(sender.endSeconds, 2.01, accuracy: 0.0001)
        XCTAssertEqual(sender.durationSeconds, 2.01, accuracy: 0.0001)
        XCTAssertEqual(sender.transferBytes, 28.1 * 1_073_741_824, accuracy: 1)
        XCTAssertEqual(sender.bitrateBitsPerSecond ?? 0, 120_000_000_000, accuracy: 1)
        XCTAssertNil(sender.jitterMS)

        let receiver = summary.rows[1]
        XCTAssertEqual(receiver.role, .receiver)
        XCTAssertNil(receiver.retransmits)
        XCTAssertEqual(receiver.roleLabel, "接收端")
        XCTAssertEqual(summary.primaryRow?.role, .receiver)
        XCTAssertEqual(summary.primaryRow?.bitrateText, "120 Gbits/sec")

        XCTAssertNil(Iperf3OutputParser.summary(from: "no summary here", mode: .client))
        XCTAssertNil(Iperf3OutputParser.summary(from: "", mode: .server))

        // Parallel streams add per-stream pairs plus [SUM] rows; [SUM] is not a bidirectional test.
        let parallelOutput = """
        [  4]   0.00-1.01   sec  9.14 GBytes  78.2 Gbits/sec    0            sender
        [  4]   0.00-1.01   sec  9.14 GBytes  78.1 Gbits/sec                  receiver
        [  6]   0.00-1.01   sec  9.03 GBytes  77.2 Gbits/sec    0            sender
        [  6]   0.00-1.01   sec  9.03 GBytes  77.2 Gbits/sec                  receiver
        [SUM]   0.00-1.01   sec  18.2 GBytes   155 Gbits/sec    0            sender
        [SUM]   0.00-1.01   sec  18.2 GBytes   155 Gbits/sec                  receiver
        """
        let parallel = try XCTUnwrap(Iperf3OutputParser.summary(from: parallelOutput, mode: .client))
        XCTAssertEqual(parallel.rows.count, 6)
        XCTAssertEqual(parallel.rows.map(\.streamID), ["4", "4", "6", "6", "SUM", "SUM"])
        XCTAssertEqual(parallel.rows[4].roleLabel, "合计 · 发送端")
        XCTAssertEqual(parallel.rows[5].roleLabel, "合计 · 接收端")
        XCTAssertTrue(parallel.rows[4].isSum)
        XCTAssertFalse(parallel.isBidirectional)
        XCTAssertEqual(parallel.primaryRow?.streamID, "SUM")
        XCTAssertEqual(parallel.primaryRow?.bitrateText, "155 Gbits/sec")
    }

    func testUDPBidirectionalAndByteFormatParsing() throws {
        let udpOutput = """
        Connecting to host 127.0.0.1, port 5299
        [  4] local 127.0.0.1 port 57304 connected to 127.0.0.1 port 5299
        [ ID] Interval           Transfer     Bitrate         Total Datagrams
        [  4]   0.00-1.00   sec  1.20 MBytes  10.0 Mbits/sec  77  
        - - - - - - - - - - - - - - - - - - - - - - - - -
        [ ID] Interval           Transfer     Bitrate         Jitter    Lost/Total Datagrams
        [  4]   0.00-1.00   sec  1.20 MBytes  10.0 Mbits/sec  0.000 ms  0/77 (0%)  sender
        [  4]   0.00-1.00   sec  1.20 MBytes  10.0 Mbits/sec  0.009 ms  0/77 (0%)  receiver

        iperf Done.
        """
        let udp = try XCTUnwrap(Iperf3OutputParser.summary(from: udpOutput, mode: .client))
        XCTAssertTrue(udp.isUDP)
        XCTAssertFalse(udp.isBidirectional)
        XCTAssertEqual(udp.rows.count, 2)
        XCTAssertEqual(udp.rows[0].role, .sender)
        XCTAssertEqual(udp.rows[0].jitterMS ?? -1, 0.000, accuracy: 0.0001)
        XCTAssertEqual(udp.rows[0].lostPackets, 0)
        XCTAssertEqual(udp.rows[0].totalPackets, 77)
        XCTAssertEqual(udp.rows[0].lossPercent ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertNil(udp.rows[0].retransmits)
        XCTAssertEqual(udp.rows[1].jitterMS ?? -1, 0.009, accuracy: 0.0001)
        XCTAssertEqual(udp.primaryRow?.role, .receiver)

        let bidirectionalOutput = """
        Connecting to host 127.0.0.1, port 5299
        [  4] local 127.0.0.1 port 56815 connected to 127.0.0.1 port 5299
        [  6] local 127.0.0.1 port 56816 connected to 127.0.0.1 port 5299
        [ ID][Role] Interval           Transfer     Bitrate         Retr  Cwnd
        [  4][TX-C]   0.00-1.01   sec  9.07 GBytes  77.5 Gbits/sec    0   4.00 MBytes       
        [  6][RX-C]   0.00-1.01   sec  9.04 GBytes  77.3 Gbits/sec                  
        - - - - - - - - - - - - - - - - - - - - - - - - -
        [ ID][Role] Interval           Transfer     Bitrate         Retr
        [  4][TX-C]   0.00-1.01   sec  9.07 GBytes  77.5 Gbits/sec    0            sender
        [  4][TX-C]   0.00-1.01   sec  9.07 GBytes  77.5 Gbits/sec                  receiver
        [  6][RX-C]   0.00-1.01   sec  9.04 GBytes  77.3 Gbits/sec    0            sender
        [  6][RX-C]   0.00-1.01   sec  9.04 GBytes  77.2 Gbits/sec                  receiver

        iperf Done.
        """
        let bidirectional = try XCTUnwrap(Iperf3OutputParser.summary(from: bidirectionalOutput, mode: .client))
        XCTAssertTrue(bidirectional.isBidirectional)
        XCTAssertFalse(bidirectional.isUDP)
        XCTAssertEqual(bidirectional.rows.count, 4)
        XCTAssertEqual(bidirectional.rows.map(\.roleTag), ["TX-C", "TX-C", "RX-C", "RX-C"])
        XCTAssertEqual(bidirectional.rows.map(\.role), [.sender, .receiver, .sender, .receiver])
        XCTAssertEqual(bidirectional.rows.map(\.roleLabel), ["客户端发送", "客户端发送", "客户端接收", "客户端接收"])
        XCTAssertEqual(bidirectional.rows[0].retransmits, 0)
        XCTAssertEqual(bidirectional.rows[2].retransmits, 0)
        XCTAssertNil(bidirectional.rows[1].retransmits)
        XCTAssertEqual(bidirectional.primaryRow?.bitrateText, "77.2 Gbits/sec")

        // `-f M` reports throughput in MBytes/sec; numbers stay parseable for summaries.
        let byteFormatOutput = """
        Connecting to host 127.0.0.1, port 5298
        [  4]   0.00-1.01   sec   622 KBytes  0.60 MBytes/sec  0.000 ms  0/39 (0%)  sender
        [  4]   0.00-1.01   sec   622 KBytes  0.60 MBytes/sec  0.034 ms  0/39 (0%)  receiver
        """
        let bytes = try XCTUnwrap(Iperf3OutputParser.summary(from: byteFormatOutput, mode: .client))
        XCTAssertEqual(bytes.rows.count, 2)
        XCTAssertEqual(bytes.rows[0].bitrateText, "0.60 MBytes/sec")
        XCTAssertEqual(bytes.rows[0].bitrateBitsPerSecond ?? 0, 4_800_000, accuracy: 1)
        XCTAssertEqual(bytes.rows[0].transferBytes, 622 * 1024, accuracy: 0.5)
        XCTAssertEqual(bytes.rows[1].jitterMS ?? -1, 0.034, accuracy: 0.0001)
        XCTAssertTrue(bytes.isUDP)
    }

    func testTimestampedTitledOutputAndGetServerOutput() throws {
        let titledOutput = """
        Sat Dec 19 21:43:08 2026 mytest:  [  4]   0.00-1.00   sec  11.3 GBytes  97014 Mbits/sec    0            sender
        Sat Dec 19 21:43:08 2026 mytest:  [  4]   0.00-1.00   sec  11.3 GBytes  96975 Mbits/sec                  receiver
        Sat Dec 19 21:43:08 2026 mytest:  iperf Done.
        """
        let titled = try XCTUnwrap(Iperf3OutputParser.summary(from: titledOutput, mode: .client))
        XCTAssertEqual(titled.rows.count, 2)
        XCTAssertEqual(titled.rows[0].role, .sender)
        XCTAssertEqual(titled.rows[0].bitrateText, "97014 Mbits/sec")
        XCTAssertEqual(titled.rows[1].role, .receiver)

        let getServerOutput = """
        Connecting to host 127.0.0.1, port 5296
        [  4]   0.00-1.00   sec  10.5 GBytes  89.9 Gbits/sec    0            sender
        [  4]   0.00-1.00   sec  10.5 GBytes  89.9 Gbits/sec                  receiver

        Server output:
        Accepted connection from 127.0.0.1, port 56938
        [  5]   0.00-1.00   sec  10.5 GBytes  89.9 Gbits/sec                  receiver

        iperf Done.
        """
        let clientSummary = try XCTUnwrap(Iperf3OutputParser.summary(from: getServerOutput, mode: .client))
        XCTAssertEqual(clientSummary.rows.count, 2)
        XCTAssertEqual(clientSummary.rows.map(\.role), [.sender, .receiver])
        XCTAssertEqual(clientSummary.rows[0].streamID, "4")

        let serverSummary = try XCTUnwrap(Iperf3OutputParser.summary(from: getServerOutput, mode: .server))
        XCTAssertEqual(serverSummary.rows.count, 1)
        XCTAssertEqual(serverSummary.rows[0].streamID, "5")
        XCTAssertEqual(serverSummary.rows[0].role, .receiver)
    }

    func testServerMultiTestParsingAndMetadata() throws {
        let serverOutput = """
        -----------------------------------------------------------
        Server listening on 5299 (test #1)
        -----------------------------------------------------------
        Accepted connection from 127.0.0.1, port 56810
        [  5]   0.00-2.01   sec  28.1 GBytes   120 Gbits/sec                  receiver
        -----------------------------------------------------------
        Server listening on 5299 (test #2)
        -----------------------------------------------------------
        Accepted connection from 127.0.0.1, port 56813
        [  5]   0.00-1.00   sec  1.20 MBytes  10.0 Mbits/sec  0.009 ms  0/77 (0%)  receiver
        -----------------------------------------------------------
        Server listening on 5299 (test #3)
        -----------------------------------------------------------
        Accepted connection from 127.0.0.1, port 56814
        [  5][RX-S]   0.00-1.01   sec  9.07 GBytes  77.5 Gbits/sec                  receiver
        [  7][TX-S]   0.00-1.01   sec  9.04 GBytes  77.3 Gbits/sec    0            sender
        -----------------------------------------------------------
        Server listening on 5299 (test #4)
        -----------------------------------------------------------
        """
        let summary = try XCTUnwrap(Iperf3OutputParser.summary(from: serverOutput, mode: .server))
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertEqual(summary.rows.map(\.roleTag), ["RX-S", "TX-S"])
        XCTAssertEqual(summary.rows.map(\.roleLabel), ["服务端接收", "服务端发送"])
        XCTAssertEqual(summary.rows[0].role, .receiver)
        XCTAssertEqual(summary.rows[1].retransmits, 0)
        XCTAssertEqual(Iperf3OutputParser.latestTestNumber(in: serverOutput), 4)
        XCTAssertTrue(Iperf3OutputParser.isServerListening(in: serverOutput))
        XCTAssertNil(Iperf3OutputParser.latestTestNumber(in: "no tests"))
        XCTAssertFalse(Iperf3OutputParser.isServerListening(in: "Connecting to host"))

        // Groups: the latest completed test is test #3 even though the server is now listening for #4.
        let groups = Iperf3OutputParser.summaryGroups(in: serverOutput)
        XCTAssertEqual(groups.count, 3)
        XCTAssertEqual(groups.last?.count, 2)
    }

    func testOutputErrorExtraction() {
        XCTAssertEqual(
            Iperf3OutputParser.errorMessage(from: "iperf3: error - unable to connect to server: Connection refused\n"),
            "unable to connect to server: Connection refused"
        )
        XCTAssertEqual(
            Iperf3OutputParser.errorMessage(from: "Sat Dec 19 21:43:08 2026 mytest: iperf3: error - unable to start listener for connections: Address already in use"),
            "unable to start listener for connections: Address already in use"
        )
        XCTAssertEqual(
            Iperf3OutputParser.errorMessage(from: "iperf3: error: option --bogus is not valid"),
            "option --bogus is not valid"
        )
        XCTAssertEqual(
            Iperf3OutputParser.errorMessage(from: "iperf3: unrecognized option `--nope'\nUsage: iperf3 [-s|-c host] [options]"),
            "unrecognized option `--nope'"
        )
        XCTAssertEqual(
            Iperf3OutputParser.errorMessage(from: "Usage: iperf3 [-s|-c host] [options]\nTry `iperf3 --help' for more information."),
            "iperf3 参数无效，请检查高级参数"
        )
        XCTAssertNil(Iperf3OutputParser.errorMessage(from: ""))
    }

    // MARK: Presets

    func testClientPresetsFillFieldsAndPreserveContext() throws {
        var base = Iperf3ClientOptions()
        base.host = "192.168.31.20"
        base.port = "5301"
        base.ipVersion = .ipv4
        base.bindAddress = "192.168.31.83"
        base.bindDevice = "en0"
        base.username = "alice"
        base.password = "secret"
        base.rsaPublicKeyPath = "/tmp/iperf3-test-key.pub"
        // Dirty scenario fields that every preset must reset.
        base.proto = .udp
        base.bitrate = "10M"
        base.parallel = "9"
        base.timeSeconds = "3"
        base.omitSeconds = "4"
        base.stopCondition = .bytes
        base.byteCount = "100M"
        base.blockCount = "10"
        base.reportFormat = .mbytes
        base.reportInterval = "9"
        base.pidFile = "/tmp/pid"
        base.debugLevel = .level3
        base.verbose = true
        base.timestamps = true
        base.timestampFormat = "%H"
        base.getServerOutput = true
        base.udpCounters64 = true
        base.repeatingPayload = true
        base.skipRxCopy = true
        base.dontFragment = true
        base.title = "stale"
        base.extraData = "stale"
        base.filePath = "/tmp/send.bin"
        base.mss = "1400"
        base.noDelay = true
        base.zerocopy = true
        base.length = "1400"
        base.windowSize = "1M"
        base.tos = "0x34"
        base.dscp = "ef"
        base.clientPort = "5400"
        base.connectTimeout = "1000"
        base.rcvTimeout = "2000"
        base.pacingTimer = "500"

        // TCP download: reverse, 10 s, 4 streams, omit first second, 1 s interval.
        let download = Iperf3ClientPreset.tcpDownload.apply(to: base)
        XCTAssertEqual(download.host, "192.168.31.20")
        XCTAssertEqual(download.port, "5301")
        XCTAssertEqual(download.ipVersion, .ipv4)
        XCTAssertEqual(download.bindAddress, "192.168.31.83")
        XCTAssertEqual(download.bindDevice, "en0")
        XCTAssertEqual(download.username, "alice")
        XCTAssertEqual(download.password, "secret")
        XCTAssertEqual(download.rsaPublicKeyPath, "/tmp/iperf3-test-key.pub")
        XCTAssertEqual(download.proto, .tcp)
        XCTAssertEqual(download.direction, .reverse)
        XCTAssertEqual(download.timeSeconds, "10")
        XCTAssertEqual(download.parallel, "4")
        XCTAssertEqual(download.omitSeconds, "1")
        XCTAssertEqual(download.reportInterval, "1")
        XCTAssertEqual(download.stopCondition, .time)
        XCTAssertEqual(download.bitrate, "")
        XCTAssertEqual(download.reportFormat, .automatic)
        XCTAssertEqual(download.pidFile, "")
        XCTAssertEqual(download.debugLevel, .off)
        XCTAssertEqual(download.filePath, "")
        XCTAssertFalse(download.verbose)
        XCTAssertFalse(download.timestamps)
        XCTAssertFalse(download.getServerOutput)
        XCTAssertFalse(download.udpCounters64)
        XCTAssertFalse(download.repeatingPayload)
        XCTAssertFalse(download.skipRxCopy)
        XCTAssertFalse(download.dontFragment)
        XCTAssertFalse(download.noDelay)
        XCTAssertFalse(download.zerocopy)
        XCTAssertEqual(download.title, "")
        XCTAssertEqual(download.extraData, "")
        XCTAssertEqual(download.mss, "")
        XCTAssertEqual(download.windowSize, "")
        XCTAssertEqual(download.clientPort, "")
        XCTAssertEqual(download.connectTimeout, "")
        XCTAssertEqual(download.pacingTimer, "")
        XCTAssertTrue(Iperf3ClientPreset.tcpDownload.matches(download))
        XCTAssertFalse(Iperf3ClientPreset.tcpUpload.matches(download))
        XCTAssertEqual(
            try Iperf3CommandBuilder.clientArguments(download),
            [
                "-c", "192.168.31.20", "-p", "5301", "-R", "-t", "10", "-P", "4", "-O", "1", "-4",
                "-B", "192.168.31.83", "--bind-dev", "en0", "-i", "1",
                "--username", "alice", "--rsa-public-key-path", "/tmp/iperf3-test-key.pub", "--forceflush"
            ]
        )
        XCTAssertEqual(Iperf3CommandBuilder.clientEnvironment(download), ["IPERF3_PASSWORD": "secret"])

        // Every client preset resets the stale UDP/TCP/file/flag fields and applies its scenario.
        let quick = Iperf3ClientPreset.quickCheck.apply(to: base)
        XCTAssertEqual(quick.timeSeconds, "3")
        XCTAssertEqual(quick.parallel, "1")
        XCTAssertEqual(quick.omitSeconds, "")
        XCTAssertEqual(quick.reportInterval, "1")
        XCTAssertEqual(quick.proto, .tcp)

        let upload = Iperf3ClientPreset.tcpUpload.apply(to: base)
        XCTAssertEqual(upload.direction, .forward)
        XCTAssertEqual(upload.timeSeconds, "10")
        XCTAssertEqual(upload.parallel, "4")
        XCTAssertEqual(upload.omitSeconds, "1")
        XCTAssertEqual(upload.reportInterval, "1")

        let bidirectional = Iperf3ClientPreset.tcpBidirectional.apply(to: base)
        XCTAssertEqual(bidirectional.direction, .bidirectional)
        XCTAssertEqual(bidirectional.timeSeconds, "10")
        XCTAssertEqual(bidirectional.parallel, "2")
        XCTAssertEqual(bidirectional.omitSeconds, "1")
        XCTAssertEqual(bidirectional.reportInterval, "1")

        let udp = Iperf3ClientPreset.udpQuality.apply(to: base)
        XCTAssertEqual(udp.proto, .udp)
        XCTAssertEqual(udp.bitrate, "100M")
        XCTAssertEqual(udp.timeSeconds, "10")
        XCTAssertEqual(udp.parallel, "1")
        XCTAssertEqual(udp.omitSeconds, "1")
        XCTAssertEqual(udp.reportInterval, "1")
        XCTAssertTrue(udp.udpCounters64)
        XCTAssertFalse(udp.repeatingPayload)
        XCTAssertFalse(udp.skipRxCopy)
        XCTAssertEqual(udp.filePath, "")
        XCTAssertTrue(Iperf3ClientPreset.udpQuality.matches(udp))
        XCTAssertEqual(
            try Iperf3CommandBuilder.clientArguments(udp),
            [
                "-c", "192.168.31.20", "-p", "5301", "-u", "-t", "10", "-b", "100M", "-O", "1", "-4",
                "-B", "192.168.31.83", "--bind-dev", "en0", "-i", "1", "--udp-counters-64bit",
                "--username", "alice", "--rsa-public-key-path", "/tmp/iperf3-test-key.pub", "--forceflush"
            ]
        )

        let multi = Iperf3ClientPreset.multiStream.apply(to: base)
        XCTAssertEqual(multi.timeSeconds, "10")
        XCTAssertEqual(multi.parallel, "8")
        XCTAssertEqual(multi.omitSeconds, "2")
        XCTAssertEqual(multi.reportInterval, "1")

        let stability = Iperf3ClientPreset.stability.apply(to: base)
        XCTAssertEqual(stability.timeSeconds, "60")
        XCTAssertEqual(stability.parallel, "4")
        XCTAssertEqual(stability.omitSeconds, "2")
        XCTAssertEqual(stability.reportInterval, "5")
        XCTAssertEqual(stability.proto, .tcp)

        // Reset-to-defaults builder keeps connection/auth context but clears scenario fields.
        let defaults = Iperf3ClientPreset.defaults(preserving: base)
        XCTAssertEqual(defaults.host, "192.168.31.20")
        XCTAssertEqual(defaults.port, "5301")
        XCTAssertEqual(defaults.ipVersion, .ipv4)
        XCTAssertEqual(defaults.username, "alice")
        XCTAssertEqual(defaults.proto, .tcp)
        XCTAssertEqual(defaults.bitrate, "")
        XCTAssertEqual(defaults.reportInterval, "")
        XCTAssertEqual(defaults.filePath, "")
        XCTAssertEqual(defaults.debugLevel, .off)
    }

    func testServerPresetsFillFieldsAndPreserveContext() throws {
        var base = Iperf3ServerOptions()
        base.port = "5302"
        base.ipVersion = .ipv4
        base.bindAddress = "192.168.31.83"
        base.bindDevice = "en0"
        base.rsaPrivateKeyPath = "/tmp/srv.key"
        base.authorizedUsersPath = "/tmp/users.csv"
        base.timeSkewThreshold = "10"
        base.usePKCS1Padding = true
        // Dirty scenario fields.
        base.oneOff = true
        base.serverBitrateLimit = "10M"
        base.idleTimeout = "5"
        base.serverMaxDuration = "9"
        base.reportInterval = "9"
        base.reportFormat = .mbytes
        base.verbose = true
        base.timestamps = true
        base.timestampFormat = "%H"
        base.rcvTimeout = "30000"
        base.pidFile = "/tmp/pid"
        base.filePath = "/tmp/recv.bin"
        base.debugLevel = .level2

        let standard = Iperf3ServerPreset.standard.apply(to: base)
        XCTAssertEqual(standard.port, "5302")
        XCTAssertEqual(standard.ipVersion, .ipv4)
        XCTAssertEqual(standard.bindAddress, "192.168.31.83")
        XCTAssertEqual(standard.bindDevice, "en0")
        XCTAssertEqual(standard.rsaPrivateKeyPath, "/tmp/srv.key")
        XCTAssertEqual(standard.authorizedUsersPath, "/tmp/users.csv")
        XCTAssertEqual(standard.timeSkewThreshold, "10")
        XCTAssertTrue(standard.usePKCS1Padding)
        XCTAssertFalse(standard.oneOff)
        XCTAssertEqual(standard.serverBitrateLimit, "")
        XCTAssertEqual(standard.idleTimeout, "")
        XCTAssertEqual(standard.serverMaxDuration, "")
        XCTAssertEqual(standard.reportInterval, "1")
        XCTAssertEqual(standard.reportFormat, .automatic)
        XCTAssertFalse(standard.verbose)
        XCTAssertFalse(standard.timestamps)
        XCTAssertEqual(standard.rcvTimeout, "")
        XCTAssertEqual(standard.pidFile, "")
        XCTAssertEqual(standard.filePath, "")
        XCTAssertEqual(standard.debugLevel, .off)
        XCTAssertTrue(Iperf3ServerPreset.standard.matches(standard))
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(standard),
            [
                "-s", "-p", "5302", "-4", "-B", "192.168.31.83", "--bind-dev", "en0", "-i", "1",
                "--rsa-private-key-path", "/tmp/srv.key", "--authorized-users-path", "/tmp/users.csv",
                "--time-skew-threshold", "10", "--use-pkcs1-padding", "--forceflush"
            ]
        )

        let oneOff = Iperf3ServerPreset.oneOff.apply(to: base)
        XCTAssertTrue(oneOff.oneOff)
        XCTAssertEqual(oneOff.idleTimeout, "60")
        XCTAssertEqual(oneOff.reportInterval, "1")
        XCTAssertEqual(oneOff.serverBitrateLimit, "")
        XCTAssertTrue(try Iperf3CommandBuilder.serverArguments(oneOff).contains("-1"))
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(oneOff),
            [
                "-s", "-p", "5302", "-1", "-4", "-B", "192.168.31.83", "--bind-dev", "en0", "-i", "1",
                "--idle-timeout", "60", "--rsa-private-key-path", "/tmp/srv.key",
                "--authorized-users-path", "/tmp/users.csv", "--time-skew-threshold", "10",
                "--use-pkcs1-padding", "--forceflush"
            ]
        )

        let limited = Iperf3ServerPreset.limited.apply(to: base)
        XCTAssertFalse(limited.oneOff)
        XCTAssertEqual(limited.serverBitrateLimit, "100M/5")
        XCTAssertEqual(limited.serverMaxDuration, "60")
        XCTAssertEqual(limited.idleTimeout, "")
        XCTAssertEqual(limited.reportInterval, "2")
        XCTAssertEqual(
            try Iperf3CommandBuilder.serverArguments(limited),
            [
                "-s", "-p", "5302", "-4", "-B", "192.168.31.83", "--bind-dev", "en0", "-i", "2",
                "--server-bitrate-limit", "100M/5", "--server-max-duration", "60",
                "--rsa-private-key-path", "/tmp/srv.key", "--authorized-users-path", "/tmp/users.csv",
                "--time-skew-threshold", "10", "--use-pkcs1-padding", "--forceflush"
            ]
        )
        XCTAssertTrue(Iperf3ServerPreset.limited.matches(limited))
        XCTAssertFalse(Iperf3ServerPreset.standard.matches(limited))

        let defaults = Iperf3ServerPreset.defaults(preserving: base)
        XCTAssertEqual(defaults.port, "5302")
        XCTAssertEqual(defaults.rsaPrivateKeyPath, "/tmp/srv.key")
        XCTAssertTrue(defaults.usePKCS1Padding)
        XCTAssertFalse(defaults.oneOff)
        XCTAssertEqual(defaults.serverBitrateLimit, "")
        XCTAssertEqual(defaults.reportInterval, "")
    }

    @MainActor
    func testViewModelPresetSelectionTrackingAndReset() {
        let model = Iperf3ViewModel()
        model.client.host = "10.0.0.5"
        model.client.port = "5300"

        model.applyClientPreset(.tcpDownload)
        XCTAssertEqual(model.selectedClientPreset, .tcpDownload)
        XCTAssertEqual(model.client.direction, .reverse)
        XCTAssertEqual(model.client.parallel, "4")
        XCTAssertEqual(model.client.host, "10.0.0.5")
        XCTAssertEqual(model.client.port, "5300")

        // Connection-context edits keep the scenario selected.
        model.client.host = "10.0.0.6"
        model.clientPresetDidChange()
        XCTAssertEqual(model.selectedClientPreset, .tcpDownload)

        // Editing any scenario field falls back to custom (no selected preset).
        model.client.parallel = "5"
        model.clientPresetDidChange()
        XCTAssertNil(model.selectedClientPreset)

        // Reset keeps host/port/auth context and restores the default TCP scenario.
        model.client.username = "alice"
        model.client.password = "pw"
        model.client.proto = .udp
        model.client.bitrate = "10M"
        model.client.reportInterval = "7"
        model.resetClientOptions()
        XCTAssertNil(model.selectedClientPreset)
        XCTAssertEqual(model.client.host, "10.0.0.6")
        XCTAssertEqual(model.client.port, "5300")
        XCTAssertEqual(model.client.proto, .tcp)
        XCTAssertEqual(model.client.direction, .forward)
        XCTAssertEqual(model.client.bitrate, "")
        XCTAssertEqual(model.client.reportInterval, "")
        XCTAssertEqual(model.client.timeSeconds, "10")
        XCTAssertEqual(model.client.username, "alice")
        XCTAssertEqual(model.client.password, "pw")

        // Applying a preset while running is ignored.
        model.startClient(customPath: "/nonexistent/iperf3-\(UUID().uuidString)", environmentVariable: "IPERF3")
        model.isRunning = true
        model.applyClientPreset(.udpQuality)
        XCTAssertNil(model.selectedClientPreset)
        model.isRunning = false

        // Server presets behave the same and preserve port/bind/auth context.
        model.server.port = "5302"
        model.server.bindDevice = "en0"
        model.applyServerPreset(.limited)
        XCTAssertEqual(model.selectedServerPreset, .limited)
        XCTAssertEqual(model.server.port, "5302")
        XCTAssertEqual(model.server.bindDevice, "en0")
        XCTAssertEqual(model.server.serverBitrateLimit, "100M/5")
        XCTAssertEqual(model.server.serverMaxDuration, "60")
        model.server.bindDevice = "en1"
        model.serverPresetDidChange()
        XCTAssertEqual(model.selectedServerPreset, .limited)
        model.server.serverMaxDuration = "120"
        model.serverPresetDidChange()
        XCTAssertNil(model.selectedServerPreset)
        model.resetServerOptions()
        XCTAssertEqual(model.server.port, "5302")
        XCTAssertEqual(model.server.bindDevice, "en1")
        XCTAssertEqual(model.server.serverBitrateLimit, "")
        XCTAssertFalse(model.server.oneOff)
    }

    // MARK: Process streaming + view model

    func testStreamingProcessDeliversOutputAndEnvironment() async throws {
        let handle = try ProcessRunner.start(
            executable: "/bin/sh",
            arguments: ["-c", "printf 'one\\n'; printf '%s' \"$RETILIUM_STREAM_TEST\" >&2; exit 3"],
            environment: ["RETILIUM_STREAM_TEST": "stream-ok"]
        )
        var out = ""
        var err = ""
        for await event in handle.events {
            switch event.stream {
            case .stdout: out += event.text
            case .stderr: err += event.text
            }
        }
        let code = await handle.waitForExit()
        XCTAssertEqual(code, 3)
        XCTAssertEqual(out, "one\n")
        XCTAssertEqual(err, "stream-ok")
    }

    @MainActor
    func testViewModelReportsMissingBinaryAndLoadsVersion() async throws {
        let directory = try makeTemporaryDirectory("vm")
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = Iperf3ViewModel()
        model.startClient(customPath: directory.appendingPathComponent("missing-iperf3").path, environmentVariable: "IPERF3")
        XCTAssertFalse(model.isRunning)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertNil(model.summary)
        XCTAssertNotNil(model.binary)
        XCTAssertFalse(model.binary?.isAvailable ?? true)

        let binaryPath = try makeExecutable(in: directory, script: "#!/bin/sh\necho 'iperf 3.22.2 (cJSON 1.7.15)'\nexit 0\n")
        await model.refreshBinary(customPath: binaryPath, environmentVariable: "IPERF3")
        XCTAssertEqual(model.binary?.isAvailable, true)
        XCTAssertEqual(model.binary?.version, "3.22.2")
        XCTAssertEqual(model.binary?.resolution.source, .customPath)
        XCTAssertEqual(model.errorMessage?.isEmpty, false, "Refreshing the binary does not clear an unrelated run error")

        await model.refreshBinary(customPath: "", environmentVariable: "BAD-NAME")
        XCTAssertEqual(model.binary?.isAvailable, false)
        XCTAssertEqual(model.binary?.resolution.failure, .invalidEnvironmentVariableName("BAD-NAME"))

        // A missing binary also blocks the server before any process is launched.
        let serverModel = Iperf3ViewModel()
        serverModel.startServer(customPath: directory.appendingPathComponent("missing-iperf3").path, environmentVariable: "IPERF3")
        XCTAssertFalse(serverModel.isRunning)
        XCTAssertNotNil(serverModel.errorMessage)

        // Validation errors surface before launch when a binary exists.
        let validationModel = Iperf3ViewModel()
        await validationModel.refreshBinary(customPath: binaryPath, environmentVariable: "IPERF3")
        validationModel.client.host = "bad host"
        validationModel.startClient(customPath: binaryPath, environmentVariable: "IPERF3")
        XCTAssertFalse(validationModel.isRunning)
        XCTAssertNotNil(validationModel.errorMessage)
        XCTAssertTrue(validationModel.errorMessage?.contains("服务器地址") ?? false)
    }

    // MARK: Live iperf3 (skipped when the user has not installed iperf3)

    @MainActor
    func testLiveClientAndServerWhenIperf3IsInstalled() async throws {
        let resolution = Iperf3BinaryResolver.resolve(
            customPath: "",
            environmentVariable: "IPERF3",
            environment: [:],
            pathDirectories: [],
            fallbackDirectories: Iperf3BinaryResolver.defaultFallbackDirectories + ["/opt/homebrew/bin"]
        )
        guard let binary = resolution.path else {
            throw XCTSkip("iperf3 is not installed on this machine")
        }
        let port = try freeLocalPort()

        let serverModel = Iperf3ViewModel()
        serverModel.server.port = String(port)
        serverModel.server.oneOff = false
        serverModel.server.reportInterval = "1"
        serverModel.startServer(customPath: binary, environmentVariable: "IPERF3")
        let serverStarted = await waitUntil(timeout: 4) {
            serverModel.output.contains("Server listening on") || serverModel.errorMessage != nil
        }
        XCTAssertTrue(serverStarted, "Server did not start: \(serverModel.output) \(serverModel.errorMessage ?? "")")
        XCTAssertNil(serverModel.errorMessage)
        XCTAssertTrue(serverModel.isRunning)
        XCTAssertEqual(serverModel.activePort, port)

        let clientModel = Iperf3ViewModel()
        clientModel.client.host = "127.0.0.1"
        clientModel.client.port = String(port)
        clientModel.client.timeSeconds = "1"
        clientModel.client.parallel = "2"
        clientModel.client.reportInterval = "1"
        clientModel.startClient(customPath: binary, environmentVariable: "IPERF3")
        let clientFinished = await waitUntil(timeout: 12) { !clientModel.isRunning }
        XCTAssertTrue(clientFinished, "Client test timed out with output: \(clientModel.output)")

        XCTAssertNil(clientModel.errorMessage, "Client error: \(clientModel.errorMessage ?? "") output: \(clientModel.output)")
        let clientSummary = try XCTUnwrap(clientModel.summary, "Client summary missing:\n\(clientModel.output)")
        // Two parallel streams: sender/receiver per stream plus the [SUM] sender/receiver pair.
        XCTAssertEqual(clientSummary.rows.count, 6)
        XCTAssertEqual(clientSummary.rows.map(\.role), [.sender, .receiver, .sender, .receiver, .sender, .receiver])
        XCTAssertEqual(clientSummary.rows.suffix(2).map(\.streamID), ["SUM", "SUM"])
        XCTAssertEqual(clientSummary.primaryRow?.streamID, "SUM")
        XCTAssertEqual(clientSummary.primaryRow?.roleLabel, "合计 · 接收端")
        XCTAssertFalse(clientSummary.isBidirectional)
        XCTAssertFalse(clientSummary.isUDP)
        XCTAssertGreaterThan(clientSummary.primaryRow?.bitrateBitsPerSecond ?? 0, 0)
        XCTAssertGreaterThan(clientSummary.primaryRow?.transferBytes ?? 0, 0)
        XCTAssertEqual(clientModel.summaryMode, .client)
        XCTAssertTrue(clientModel.output.contains("sender"))
        XCTAssertTrue(clientModel.output.contains("receiver"))

        // The persistent server keeps running, records the latest test, then stops cleanly on request.
        let serverSawResult = await waitUntil(timeout: 5) { serverModel.summary != nil }
        XCTAssertTrue(serverSawResult, "Server did not report a summary:\n\(serverModel.output)")
        XCTAssertTrue(serverModel.isRunning)
        let serverSummary = try XCTUnwrap(serverModel.summary)
        XCTAssertFalse(serverSummary.rows.isEmpty)
        XCTAssertTrue(serverSummary.rows.allSatisfy { $0.role == .receiver })
        XCTAssertEqual(serverModel.summaryMode, .server)
        XCTAssertGreaterThan(serverModel.latestTestNumber ?? 0, 0)

        serverModel.stop()
        let serverStopped = await waitUntil(timeout: 5) { !serverModel.isRunning }
        XCTAssertTrue(serverStopped, "Server did not stop in time")
        XCTAssertNil(serverModel.errorMessage, "A user-requested stop is not an error")
        XCTAssertFalse(serverModel.isStopping)
    }

    private func freeLocalPort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw XCTSkip("Unable to create a socket") }
        defer { Darwin.close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw XCTSkip("Unable to bind a local socket") }
        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else { throw XCTSkip("Unable to read the bound port") }
        return Int(UInt16(bigEndian: bound.sin_port))
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval, condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}

private extension Iperf3BinaryResolution.Failure {
    func isEnvironmentVariableNotExecutable(_ name: String) -> Bool {
        if case .environmentVariableNotExecutable(let variable, _) = self {
            return variable == name
        }
        return false
    }
}
