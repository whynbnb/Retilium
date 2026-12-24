import XCTest
import Darwin
@testable import Retilium

// MARK: - Local socket helpers

private final class TestListener {
    let fd: Int32
    let port: Int

    init() throws {
        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { throw POSIXError(.ENFILE) }
        var reuse: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(socketFD, 8) == 0 else {
            Darwin.close(socketFD)
            throw POSIXError(.EADDRINUSE)
        }

        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(socketFD, $0, &length)
            }
        }
        fd = socketFD
        port = Int(UInt16(bigEndian: actual.sin_port))
    }

    func close() {
        Darwin.close(fd)
    }
}

private func closedLoopbackPort() -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return 1 }
    defer { Darwin.close(fd) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = 0
    address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    _ = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    var actual = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &actual) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            getsockname(fd, $0, &length)
        }
    }
    return Int(UInt16(bigEndian: actual.sin_port))
}

// MARK: - Live service tests

final class RetiliumIntegrationTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.apply(.chinese)
    }

    func testLivePortScannerFindsListenerAndSkipsClosedPort() async throws {
        let listener = try TestListener()
        defer { listener.close() }
        let closedPort = closedLoopbackPort()
        let ip = "127.0.0.1"
        let ipValue = IPv4.parse(ip)!
        let targets = [
            PortTarget(ipValue: ipValue, port: listener.port),
            PortTarget(ipValue: ipValue, port: closedPort)
        ]
        let started = Date()
        let results = await PortScanner.scan(targets: targets, timeout: 0.4, concurrency: 32)
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertTrue(results.contains { $0.port == listener.port }, "The scanner must find the listening socket")
        XCTAssertFalse(results.contains { $0.port == closedPort }, "The closed loopback port must not be reported as open")
        XCTAssertLessThan(elapsed, 2.0, "Loopback probes should complete quickly")
    }

    func testLivePortScannerLargeRangeOnLoopbackIsFast() async throws {
        let listener = try TestListener()
        defer { listener.close() }
        let ip = "127.0.0.1"
        let ipValue = IPv4.parse(ip)!
        let ports = Array(1...4096) + [listener.port]
        let targets = ports.map { PortTarget(ipValue: ipValue, port: $0) }
        let started = Date()
        let results = await PortScanner.scan(targets: targets, timeout: 0.25, concurrency: 448)
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertTrue(results.contains { $0.port == listener.port })
        XCTAssertLessThan(elapsed, 3.0, "4096 loopback ports should scan in well under three seconds, took \(elapsed)s")
    }

    func testLivePortScannerHonoursCancellation() async throws {
        let ip = "127.0.0.1"
        let ipValue = IPv4.parse(ip)!
        // A non-routable TEST-NET address makes each connection wait for its timeout, so cancellation is observable.
        let targets = (1...2000).map { PortTarget(ipValue: IPv4.parse("192.0.2.1")!, port: $0) }
        let cancellation = ScanCancellation()
        let task = Task {
            await PortScanner.scan(targets: targets, timeout: 0.5, concurrency: 64, cancellation: cancellation)
        }
        try await Task.sleep(for: .milliseconds(120))
        cancellation.cancel()
        let started = Date()
        let results = await task.value
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertTrue(results.isEmpty)
        XCTAssertLessThan(elapsed, 1.5, "Cancellation should stop the event loop promptly")
        _ = ipValue
    }

    func testLiveICMPPingLoopback() async {
        let rtt = await ICMPPinger.ping(ip: "127.0.0.1", timeout: 0.8)
        XCTAssertNotNil(rtt, "The unprivileged ICMP datagram socket should receive echo replies from loopback")
        if let rtt { XCTAssertGreaterThanOrEqual(rtt, 0) }
    }

    func testICMPEchoRequestSequenceAndReplyParsing() {
        let request = ICMPPinger.makeEchoRequest(sequence: 0x1234)
        XCTAssertEqual(request[0], 8, "Echo request type")
        XCTAssertEqual((UInt16(request[6]) << 8) | UInt16(request[7]), 0x1234, "Sequence belongs in bytes 6–7")
        // Verify the ICMP checksum sums to 0xFFFF.
        var sum: UInt32 = 0
        var index = 0
        while index + 1 < request.count {
            sum += (UInt32(request[index]) << 8) | UInt32(request[index + 1])
            index += 2
        }
        while (sum >> 16) != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        XCTAssertEqual(sum & 0xFFFF, 0xFFFF)

        var reply = [UInt8](repeating: 0, count: 8)
        reply[0] = 0 // echo reply
        reply[6] = 0xAB
        reply[7] = 0xCD
        reply.withUnsafeBufferPointer { buffer in
            XCTAssertEqual(ICMPPinger.parseEchoReply(buffer), 0xABCD)
        }
        var framed = [UInt8](repeating: 0, count: 28)
        framed[0] = 0x45 // IPv4, 20-byte header
        framed[20] = 0
        framed[26] = 0x12
        framed[27] = 0x34
        framed.withUnsafeBufferPointer { buffer in
            XCTAssertEqual(ICMPPinger.parseEchoReply(buffer), 0x1234)
        }
        var requestReply = reply
        requestReply[0] = 8 // echo request, not a reply
        requestReply.withUnsafeBufferPointer { buffer in
            XCTAssertNil(ICMPPinger.parseEchoReply(buffer))
        }
    }

    func testLiveICMPSweepMatchesMultipleHostsBySequence() async {
        let snapshot = await NetworkInfoService.load()
        let loopback = IPv4.parse("127.0.0.1")!
        var hosts = [loopback]
        if let local = snapshot.activeInterfaces.compactMap({ $0.primaryIPv4?.address }).first, local != loopback {
            hosts.append(local)
        }
        let results = await ICMPPinger.sweep(hosts: hosts, timeout: 1.0)
        XCTAssertNotNil(results[loopback], "Loopback must answer")
        if hosts.count > 1 {
            XCTAssertNotNil(results[hosts[1]], "The second host must match its own sequence instead of the first host's entry")
        }
    }

    func testLiveLocalPortScanFindsOwnListener() async throws {
        let listener = try TestListener()
        defer { listener.close() }
        let result = try await LocalPortService.scan(includeSystemProcesses: false)
        let match = result.entries.first { $0.port == listener.port && $0.transport == .tcp }
        XCTAssertNotNil(match, "lsof should report the TCP listener opened by this test")
        XCTAssertEqual(match?.pid, getpid())
        XCTAssertEqual(match?.addresses, ["127.0.0.1"])
        XCTAssertFalse(result.isPrivileged)
    }

    func testLiveNetworkInterfaceDiscovery() async {
        let snapshot = await NetworkInfoService.load()
        XCTAssertFalse(snapshot.interfaces.isEmpty, "At least one non-loopback interface should exist")
        XCTAssertNotNil(snapshot.primaryInterface?.primaryIPv4)
        XCTAssertFalse(snapshot.localIPv4Addresses.isEmpty)
        // DNS servers should be ordered with IPv4 resolvers first.
        if let firstIPv6 = snapshot.dnsServers.firstIndex(where: { $0.contains(":") }),
           let lastIPv4 = snapshot.dnsServers.lastIndex(where: { IPv4.parse($0) != nil }) {
            XCTAssertLessThan(lastIPv4, firstIPv6)
        }
    }

    func testLiveSystemSnapshot() async {
        let snapshot = await SystemInfoService.load()
        XCTAssertFalse(snapshot.hardware.chip.isEmpty)
        XCTAssertGreaterThan(snapshot.hardware.totalCores, 0)
        XCTAssertGreaterThan(snapshot.hardware.memoryBytes, 0)
        XCTAssertEqual(snapshot.hardware.architecture, "arm64")
        XCTAssertGreaterThan(snapshot.hardware.storageTotalBytes, 0)
        XCTAssertFalse(snapshot.software.osVersion.isEmpty)
        XCTAssertTrue(snapshot.software.osName.hasPrefix("macOS"))
    }

    func testOUIDatabaseHasExpectedEntries() {
        XCTAssertEqual(OUIStore.vendor(prefix: "D011E5"), "Apple")
        XCTAssertEqual(OUIStore.vendor(forMAC: "50:4F:3B:13:EE:18"), OUIStore.vendor(prefix: "504F3B"))
        XCTAssertGreaterThan(OUIStore.prefixCount, 40_000)
    }

    func testBonjourDiscoveryRunsCleanly() async {
        let discovery = BonjourDiscovery()
        let records = await discovery.run(duration: 0.5)
        // Depending on local-network permissions and the current network the result may be empty,
        // but every returned record must be well-formed.
        for record in records {
            XCTAssertFalse(record.serviceName.isEmpty)
            XCTAssertTrue(record.type.hasPrefix("_"))
            XCTAssertFalse(record.type.hasSuffix("."))
            XCTAssertGreaterThanOrEqual(record.port, 0)
            if let ip = record.ip { XCTAssertNotNil(IPv4.parse(ip)) }
        }
    }
}

// MARK: - Pure merge logic tests

final class LANMergeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.apply(.chinese)
    }

    override func tearDown() {
        L10n.apply(.chinese)
        super.tearDown()
    }

    private func makeInterface(gateway: String?) -> LANInterface {
        let network = IPv4Network(address: IPv4.parse("192.168.50.10")!, netmask: IPv4.mask(forPrefix: 24), prefixLength: 24)
        return LANInterface(name: "en0", displayName: "以太网", network: network, macAddress: "AA:BB:CC:DD:EE:FF", index: 7, isPrimary: true, gateway: gateway)
    }

    func testMergeCombinesAllDiscoveryChannels() {
        let interface = makeInterface(gateway: "192.168.50.1")
        let ping: [UInt32: Double] = [
            IPv4.parse("192.168.50.1")!: 1.5,
            IPv4.parse("192.168.50.20")!: 2.4,
            IPv4.parse("192.168.50.10")!: 0.1 // local host, must be excluded
        ]
        let tcp = [
            OpenPortResult(ip: "192.168.50.20", port: 445, latencyMS: 1.2, service: "SMB"),
            OpenPortResult(ip: "192.168.50.20", port: 80, latencyMS: 0.8, service: "HTTP"),
            OpenPortResult(ip: "192.168.50.30", port: 22, latencyMS: 0.5, service: "SSH")
        ]
        let arp = [
            ARPEntry(ip: "192.168.50.1", mac: "D0:11:E5:AA:BB:CC", interfaceName: "en0"),
            ARPEntry(ip: "192.168.50.20", mac: "D0:11:E5:00:00:01", interfaceName: "en0"),
            ARPEntry(ip: "192.168.50.99", mac: "D0:11:E5:00:00:02", interfaceName: "en1"), // wrong interface
            ARPEntry(ip: "192.168.51.5", mac: "D0:11:E5:00:00:03", interfaceName: "en0")   // wrong subnet
        ]
        let bonjour = [
            BonjourRecord(ip: "192.168.50.40", serviceName: "客厅电视", type: "_airplay._tcp", port: 7000, hostname: "LivingRoom.local", txt: ["model": "AppleTV6,2"]),
            BonjourRecord(ip: "192.168.50.60", serviceName: "办公室打印机", type: "_ipp._tcp", port: 631, hostname: "Printer.local", txt: [:]),
            BonjourRecord(ip: "192.168.50.10", serviceName: "本机服务", type: "_ssh._tcp", port: 22, hostname: "mac.local", txt: [:])
        ]

        let devices = LANScanner.merge(
            interface: interface, localIPs: ["192.168.50.10"], ping: ping, tcpResults: tcp, arpEntries: arp, bonjourRecords: bonjour
        )
        XCTAssertEqual(devices.map(\.ip), ["192.168.50.1", "192.168.50.20", "192.168.50.30", "192.168.50.40", "192.168.50.60"])

        let gateway = devices[0]
        XCTAssertTrue(gateway.isGateway)
        XCTAssertEqual(gateway.displayName, "网关设备")
        XCTAssertEqual(gateway.discoveryMethods, [.icmp, .arp])
        XCTAssertEqual(gateway.vendor, "Apple")

        let workstation = devices[1]
        XCTAssertEqual(workstation.discoveryMethods, [.icmp, .arp, .tcp])
        XCTAssertEqual(workstation.sortedPorts.map(\.port), [80, 445])
        XCTAssertEqual(workstation.macAddress, "D0:11:E5:00:00:01")
        XCTAssertEqual(workstation.latencyMS, 2.4)
        XCTAssertEqual(workstation.displayName, "Apple")

        let sshHost = devices[2]
        XCTAssertEqual(sshHost.discoveryMethods, [.tcp])
        XCTAssertEqual(sshHost.sortedPorts.map(\.port), [22])
        XCTAssertEqual(sshHost.kind, .computer)

        let tv = devices[3]
        XCTAssertEqual(tv.displayName, "客厅电视")
        XCTAssertEqual(tv.hostname, "LivingRoom.local")
        XCTAssertEqual(tv.bonjourServices.first?.txt["model"], "AppleTV6,2")
        XCTAssertEqual(tv.kind, .tv)
        XCTAssertEqual(tv.discoveryMethods, [.bonjour])

        let printer = devices[4]
        XCTAssertEqual(printer.kind, .printer)
        XCTAssertEqual(printer.displayName, "办公室打印机")
    }

    func testReverseDNSHostnamesFillMissingNamesWithoutOverridingBonjour() {
        let interface = makeInterface(gateway: "192.168.50.1")
        let ping: [UInt32: Double] = [
            IPv4.parse("192.168.50.1")!: 1.0,
            IPv4.parse("192.168.50.20")!: 2.0
        ]
        let tcp = [OpenPortResult(ip: "192.168.50.40", port: 22, latencyMS: 1.0, service: "SSH")]
        let bonjour = [
            BonjourRecord(ip: "192.168.50.20", serviceName: "Homelab", type: "_smb._tcp", port: 445, hostname: "Homelab.local", txt: [:])
        ]
        let reverseDNS = [
            "192.168.50.1": "xiaomi-router.",          // router DHCP name (trailing dot trimmed)
            "192.168.50.20": "router-alias",           // Bonjour hostname must win
            "192.168.50.30": "ghost",                  // not discovered: must not create a device
            "192.168.50.40": "192.168.50.40"           // numeric placeholder must be ignored
        ]
        let devices = LANScanner.merge(
            interface: interface, localIPs: [], ping: ping, tcpResults: tcp, arpEntries: [],
            bonjourRecords: bonjour, reverseDNS: reverseDNS
        )
        let router = devices.first { $0.ip == "192.168.50.1" }
        XCTAssertEqual(router?.hostname, "xiaomi-router")
        XCTAssertEqual(router?.displayName, "xiaomi-router")
        XCTAssertEqual(devices.first { $0.ip == "192.168.50.20" }?.hostname, "Homelab.local")
        XCTAssertEqual(devices.first { $0.ip == "192.168.50.20" }?.displayName, "Homelab")
        XCTAssertNil(devices.first { $0.ip == "192.168.50.30" })
        XCTAssertNil(devices.first { $0.ip == "192.168.50.40" }?.hostname)
        XCTAssertEqual(devices.first { $0.ip == "192.168.50.40" }?.displayName, "未知设备")
    }

    func testTCPProbeHostsGatesByARPAndPingWithSafeFallback() {
        let interface = makeInterface(gateway: "192.168.50.1")
        let hosts = (1...10).compactMap { IPv4.parse("192.168.50.\($0)") }
        let arp = [
            ARPEntry(ip: "192.168.50.1", mac: "D0:11:E5:AA:BB:CC", interfaceName: "en0"),
            ARPEntry(ip: "192.168.50.2", mac: "D0:11:E5:00:00:01", interfaceName: "en0"),
            ARPEntry(ip: "192.168.50.3", mac: "D0:11:E5:00:00:02", interfaceName: "en1"),
            ARPEntry(ip: "192.168.51.5", mac: "D0:11:E5:00:00:03", interfaceName: "en0")
        ]
        let ping: [UInt32: Double] = [
            IPv4.parse("192.168.50.4")!: 1.0,
            IPv4.parse("192.168.50.99")!: 1.0
        ]
        let gated = LANScanner.tcpProbeHosts(
            probeHosts: hosts,
            includedLocalIPs: ["192.168.50.5"],
            ping: ping,
            arpEntries: arp,
            interface: interface
        )
        XCTAssertEqual(
            gated.map(IPv4.string),
            ["192.168.50.1", "192.168.50.2", "192.168.50.4", "192.168.50.5"],
            "Only ARP/ICMP confirmed hosts on this interface, the gateway and included local addresses are probed"
        )

        // An empty or unreadable ARP table keeps the complete host list.
        XCTAssertEqual(
            LANScanner.tcpProbeHosts(probeHosts: hosts, includedLocalIPs: [], ping: ping, arpEntries: [], interface: interface),
            hosts
        )
        // ARP entries only on another interface do not count as readable entries for this subnet.
        let otherInterface = [ARPEntry(ip: "192.168.50.2", mac: "D0:11:E5:00:00:01", interfaceName: "en1")]
        XCTAssertEqual(
            LANScanner.tcpProbeHosts(probeHosts: hosts, includedLocalIPs: [], ping: [:], arpEntries: otherInterface, interface: interface),
            hosts
        )
        // If ARP only confirms a host that was excluded from probing (and there is no gateway
        // to probe), fall back to the full list instead of scanning nothing.
        let localOnly = [ARPEntry(ip: "192.168.50.10", mac: "AA:BB:CC:DD:EE:FF", interfaceName: "en0")]
        let excludedLocalHosts = hosts.filter { $0 != IPv4.parse("192.168.50.10")! }
        XCTAssertEqual(
            LANScanner.tcpProbeHosts(
                probeHosts: excludedLocalHosts, includedLocalIPs: [], ping: [:], arpEntries: localOnly,
                interface: makeInterface(gateway: nil)
            ),
            excludedLocalHosts
        )
    }

    func testMergeAttachesUnresolvedBonjourServicesByHostname() {
        let interface = makeInterface(gateway: "192.168.50.1")
        let ping: [UInt32: Double] = [IPv4.parse("192.168.50.20")!: 1.0]
        let bonjour = [
            BonjourRecord(ip: "192.168.50.20", serviceName: "Living Room", type: "_airplay._tcp", port: 7000, hostname: "LivingRoom.local", txt: [:]),
            BonjourRecord(ip: nil, serviceName: "Living Room", type: "_raop._tcp", port: 7000, hostname: "LivingRoom.local.", txt: ["am": "AppleTV6,2"]),
            BonjourRecord(ip: nil, serviceName: "Ghost", type: "_ssh._tcp", port: 22, hostname: "Unknown.local", txt: [:])
        ]
        let devices = LANScanner.merge(
            interface: interface, localIPs: [], ping: ping, tcpResults: [], arpEntries: [], bonjourRecords: bonjour
        )
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].bonjourServices.map(\.type).sorted(), ["_airplay._tcp", "_raop._tcp"])
        XCTAssertEqual(devices[0].mdnsName, "LivingRoom.local")
        XCTAssertTrue(devices[0].discoveryMethods.contains(.bonjour))
    }

    func testReverseDNSHostnameParsing() {
        XCTAssertEqual(ReverseDNS.parseHostname("  oneplus-pad-pro. ", ip: "192.168.31.32"), "oneplus-pad-pro")
        XCTAssertEqual(ReverseDNS.parseHostname("DESKTOP-AI040FC", ip: "192.168.31.224"), "DESKTOP-AI040FC")
        XCTAssertEqual(ReverseDNS.parseHostname("ipad", ip: "192.168.31.250"), "ipad")
        XCTAssertNil(ReverseDNS.parseHostname("192.168.31.101", ip: "192.168.31.101"))
        XCTAssertNil(ReverseDNS.parseHostname("192.168.31.102", ip: "192.168.31.101"))
        XCTAssertNil(ReverseDNS.parseHostname("localhost", ip: "127.0.0.1"))
        XCTAssertNil(ReverseDNS.parseHostname("1.31.168.192.in-addr.arpa", ip: "192.168.31.1"))
        XCTAssertNil(ReverseDNS.parseHostname("", ip: "192.168.31.1"))
        XCTAssertNil(ReverseDNS.parseHostname("bad name", ip: "192.168.31.1"))
    }

    func testMergeIncludesLocalHostOnlyWhenProvided() {
        let interface = makeInterface(gateway: nil)
        let localIPs: Set<String> = ["192.168.50.10", "10.0.0.5"]
        let localHosts = [
            LocalHostInfo(
                ip: "192.168.50.10", macAddress: "D0:11:E5:79:F0:7D",
                interfaceName: "en0", interfaceDisplayName: "Ethernet", hostname: "Mac-mini.local"
            ),
            LocalHostInfo(
                ip: "192.168.50.20", macAddress: "D0:11:E5:AA:BB:CC",
                interfaceName: "en1", interfaceDisplayName: "Wi-Fi", hostname: "Other.local"
            ),
            LocalHostInfo(
                ip: "10.0.0.5", macAddress: "D0:11:E5:00:00:99",
                interfaceName: "en2", interfaceDisplayName: "Wi-Fi", hostname: "Outside.local"
            )
        ]
        let ping: [UInt32: Double] = [
            IPv4.parse("192.168.50.1")!: 1.0,
            IPv4.parse("192.168.50.10")!: 0.2,
            IPv4.parse("192.168.50.20")!: 0.3
        ]
        let tcp = [OpenPortResult(ip: "192.168.50.10", port: 22, latencyMS: 0.15, service: "SSH")]
        let bonjour = [
            BonjourRecord(ip: "192.168.50.10", serviceName: "Mac-mini", type: "_companion-link._tcp", port: 49152, hostname: "Mac-mini.local", txt: [:])
        ]
        let devices = LANScanner.merge(
            interface: interface, localIPs: localIPs, ping: ping, tcpResults: tcp, arpEntries: [],
            bonjourRecords: bonjour, localHosts: localHosts
        )
        // Both local addresses inside the scanned subnet are included; the one outside it is not.
        XCTAssertEqual(devices.map(\.ip), ["192.168.50.1", "192.168.50.10", "192.168.50.20"])

        let local = devices[1]
        XCTAssertTrue(local.isLocal)
        XCTAssertFalse(local.isGateway)
        XCTAssertEqual(local.macAddress, "D0:11:E5:79:F0:7D")
        XCTAssertEqual(local.vendor, "Apple")
        XCTAssertEqual(local.hostname, "Mac-mini.local")
        XCTAssertEqual(local.displayName, "Mac-mini")
        XCTAssertEqual(local.kind, .computer)
        XCTAssertEqual(local.sortedPorts.map(\.port), [22])
        XCTAssertEqual(local.discoveryMethods, [.icmp, .tcp, .bonjour])
        XCTAssertEqual(local.localInterfaceName, "en0")
        XCTAssertEqual(local.localInterfaceLabel, "以太网 (en0)")
        XCTAssertEqual(local.icmpLatencyMS ?? -1, 0.2, accuracy: 0.0001)

        let secondLocal = devices[2]
        XCTAssertTrue(secondLocal.isLocal)
        XCTAssertEqual(secondLocal.hostname, "Other.local")
        XCTAssertEqual(secondLocal.displayName, "Other")
        XCTAssertEqual(secondLocal.localInterfaceLabel, "Wi-Fi (en1)")
        XCTAssertFalse(devices.contains { $0.ip == "10.0.0.5" })

        // Without localHosts (the default) local addresses stay excluded, as before.
        let excluded = LANScanner.merge(
            interface: interface, localIPs: localIPs, ping: ping, tcpResults: tcp, arpEntries: [], bonjourRecords: bonjour
        )
        XCTAssertEqual(excluded.map(\.ip), ["192.168.50.1", "192.168.50.20"])
    }

    func testLocalHostIsNeverInferredAsGateway() {
        let network = IPv4Network(address: IPv4.parse("192.168.50.1")!, netmask: IPv4.mask(forPrefix: 24), prefixLength: 24)
        let interface = LANInterface(name: "en0", displayName: "以太网", network: network, macAddress: "D0:11:E5:79:F0:7D", index: 7, isPrimary: true, gateway: nil)
        let host = LocalHostInfo(
            ip: "192.168.50.1", macAddress: "D0:11:E5:79:F0:7D",
            interfaceName: "en0", interfaceDisplayName: "Ethernet", hostname: "Mac-mini.local"
        )
        let devices = LANScanner.merge(
            interface: interface, localIPs: [], ping: [:], tcpResults: [], arpEntries: [], bonjourRecords: [], localHosts: [host]
        )
        XCTAssertEqual(devices.map(\.ip), ["192.168.50.1"])
        XCTAssertEqual(devices.first?.isLocal, true)
        XCTAssertEqual(devices.first?.isGateway, false)
        XCTAssertEqual(devices.first?.localInterfaceLabel, "以太网 (en0)")
    }

    @MainActor
    func testIncludeLocalHostsDefaultsOnAndPersists() {
        let defaults = UserDefaults.standard
        let key = LANScannerViewModel.includeLocalHostsKey
        let previous = defaults.object(forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        defaults.removeObject(forKey: key)
        let first = LANScannerViewModel()
        XCTAssertTrue(first.includeLocalHosts, "The option must default to on when nothing is stored")

        first.includeLocalHosts = false
        XCTAssertNotNil(defaults.object(forKey: key))
        XCTAssertFalse(defaults.bool(forKey: key))

        let second = LANScannerViewModel()
        XCTAssertFalse(second.includeLocalHosts, "The option must be restored from UserDefaults")

        second.includeLocalHosts = true
        XCTAssertTrue(defaults.bool(forKey: key))
        XCTAssertTrue(LANScannerViewModel().includeLocalHosts)

        // Toggling must show/hide local entries in the already-scanned list immediately.
        let remote = DiscoveredDevice(
            ip: "192.168.50.1", macAddress: nil, vendor: nil, hostname: nil, bonjourName: nil,
            openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [], lastSeen: Date(), isGateway: true
        )
        let local = DiscoveredDevice(
            ip: "192.168.50.10", macAddress: "D0:11:E5:79:F0:7D", vendor: "Apple", hostname: "Mac-mini.local",
            bonjourName: nil, openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [],
            lastSeen: Date(), isGateway: false, isLocal: true
        )
        let scan = LANScanResult(
            devices: [remote, local], duration: 1, totalHosts: 254, arpDeviceCount: 0, bonjourRecordCount: 0,
            scannedAt: Date(), interface: makeInterface(gateway: "192.168.50.1")
        )
        let model = LANScannerViewModel()
        model.lastScan = scan
        model.devices = scan.devices
        model.includeLocalHosts = false
        XCTAssertEqual(model.devices.map(\.ip), ["192.168.50.1"])
        XCTAssertEqual(model.lastScan?.devices.count, 2, "The full scan result is kept so re-enabling restores local entries without rescanning")
        model.includeLocalHosts = true
        XCTAssertEqual(model.devices.map(\.ip), ["192.168.50.1", "192.168.50.10"])
    }

    // MARK: Enrichment: NetBIOS, IPv6, identification, aliases

    private func data(hex: String) -> Data {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<next], radix: 16) ?? 0)
            index = next
        }
        return Data(bytes)
    }

    func testNetBIOSQueryLayoutAndResponseParsing() {
        let query = NetBIOSService.makeQuery(transactionID: 0x4242)
        XCTAssertEqual(query.count, 50)
        XCTAssertEqual(Array(query.prefix(2)), [0x42, 0x42])
        XCTAssertEqual(Array(query.suffix(4)), [0x00, 0x21, 0x00, 0x01])

        // Captured NBSTAT response from a Samba host advertising HOMELAB / WORKGROUP.
        let homelabHex = "42428400000000010000000020434b41414141414141414141414141414141414141414141414141414141414100002100010000000000ad07484f4d454c41422020202020202020000400484f4d454c41422020202020202020030400484f4d454c4142202020202020202020040001025f5f4d5342524f5753455f5f02018400574f524b47524f5550202020202020008400574f524b47524f55502020202020201d0400574f524b47524f55502020202020201e840000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
        let homelab = NetBIOSService.parseResponse(data(hex: homelabHex), transactionID: 0x4242)
        XCTAssertEqual(homelab?.name, "HOMELAB")
        XCTAssertEqual(homelab?.domain, "WORKGROUP")
        XCTAssertNil(NetBIOSService.parseResponse(data(hex: homelabHex), transactionID: 0x1111), "Mismatched transaction IDs must be ignored")

        // Captured NBSTAT response from macOS file sharing advertising a workstation name only.
        let macHex = "42428400000000010000000020434b4141414141414141414141414141414141414141414141414141414141410000210001000000000041014d41432d4d494e4920202020202020006400d011e579f07d00000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
        let mac = NetBIOSService.parseResponse(data(hex: macHex), transactionID: 0x4242)
        XCTAssertEqual(mac?.name, "MAC-MINI")
        XCTAssertNil(mac?.domain)
        XCTAssertNil(NetBIOSService.parseResponse(Data([0x00, 0x01, 0x02])))
    }

    func testEUI64LinkLocalAndIPv6Classification() {
        XCTAssertEqual(IPv6Discovery.eui64LinkLocal(forMAC: "50:4F:3B:13:EE:18"), "fe80::524f:3bff:fe13:ee18")
        XCTAssertEqual(IPv6Discovery.eui64LinkLocal(forMAC: "D6:51:EB:55:BD:27"), "fe80::d451:ebff:fe55:bd27")
        XCTAssertEqual(IPv6Discovery.eui64LinkLocal(forMAC: "3A:D5:ED:6D:36:34"), "fe80::38d5:edff:fe6d:3634")
        XCTAssertNil(IPv6Discovery.eui64LinkLocal(forMAC: "not-a-mac"))

        XCTAssertTrue(IPv6Discovery.isLinkLocal("FE80::1"))
        XCTAssertFalse(IPv6Discovery.isLinkLocal("2408:820c::1"))
        XCTAssertTrue(IPv6Discovery.isGlobalUnicast("2408:820c:342d:6e11::201"))
        XCTAssertTrue(IPv6Discovery.isGlobalUnicast("fd00:6969:6969::1"))
        XCTAssertTrue(IPv6Discovery.isUniqueLocal("fd00:6969:6969::1"))
        XCTAssertFalse(IPv6Discovery.isUniqueLocal("2408:820c::1"))
        XCTAssertFalse(IPv6Discovery.isGlobalUnicast("fe80::1"))
        XCTAssertFalse(IPv6Discovery.isGlobalUnicast("ff02::1"))
        XCTAssertFalse(IPv6Discovery.isGlobalUnicast("::1"))
        XCTAssertFalse(IPv6Discovery.isGlobalUnicast("::ffff:192.168.31.1"))
        XCTAssertEqual(IPv6Discovery.canonical("2408:820C:342D:6E11:0000:0000:0000:0201"), "2408:820c:342d:6e11::201")
        XCTAssertNil(IPv6Discovery.canonical("192.168.31.1"))
    }

    func testIPv6AttributionByEUI64NeighborAndHostname() {
        func device(_ ip: String, mac: String?, hostname: String? = nil, mdnsName: String? = nil, local: String? = nil) -> DiscoveredDevice {
            var d = DiscoveredDevice(
                ip: ip, macAddress: mac, vendor: nil, hostname: hostname, bonjourName: nil,
                openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [], lastSeen: Date(), isGateway: false
            )
            d.mdnsName = mdnsName
            d.localInterfaceName = local
            if local != nil { d.isLocal = true }
            return d
        }
        let devices = [
            device("192.168.31.32", mac: "3A:D5:ED:6D:36:34", hostname: "oneplus-pad-pro", mdnsName: nil, local: nil),
            device("192.168.31.83", mac: "D0:11:E5:79:F0:7D", hostname: "Mac-mini.local", mdnsName: "Mac-mini.local", local: "en0"),
            device("192.168.31.42", mac: "EE:A9:EB:82:5B:09", hostname: "Mac-mini.local", mdnsName: "Mac-mini.local", local: "en1"),
            device("192.168.31.176", mac: "BC:24:11:90:45:EF"),
            device("192.168.31.103", mac: "1C:69:7A:0F:76:D6", hostname: "Homelab.local", mdnsName: "Homelab.local")
        ]
        let replies: Set<String> = [
            "fe80::38d5:edff:fe6d:3634", // EUI-64 of 192.168.31.32
            "fe80::1"                      // loopback-ish, must be ignored
        ]
        let neighbors = [
            IPv6Neighbor(address: "fe80::897:df9a:16ac:431a", mac: "EE:A9:EB:82:5B:09", interfaceName: "en1"), // other interface: skipped
            IPv6Neighbor(address: "2408:820c:342d:6e11:be24:11ff:fe90:45ef", mac: "BC:24:11:90:45:EF", interfaceName: "en0"),
            IPv6Neighbor(address: "fe80::524f:3bff:fe13:ee18", mac: "50:4F:3B:13:EE:18", interfaceName: "en0") // unknown MAC
        ]
        let named = [
            "homelab.local": ["2408:820c:342a:6a10:524f:3bff:fe13:ee18", "fd00:6969:6969::1"],
            "mac-mini.local": ["fe80::c78:e19b:a730:bbff", "2408:820c:342d:6e11:8bc:1591:873a:925c"]
        ]
        let map = IPv6Discovery.attribute(
            devices: devices, linkLocalReplies: replies, neighbors: neighbors,
            namedAddresses: named, interfaceName: "en0"
        )
        XCTAssertEqual(map["192.168.31.32"], ["fe80::38d5:edff:fe6d:3634"])
        XCTAssertEqual(map["192.168.31.176"], ["2408:820c:342d:6e11:be24:11ff:fe90:45ef"])
        XCTAssertEqual(map["192.168.31.103"], ["2408:820c:342a:6a10:524f:3bff:fe13:ee18", "fd00:6969:6969::1"])
        // Local en0 gets link-local + global; local en1 (other interface) must not inherit en0's link-local.
        XCTAssertEqual(map["192.168.31.83"], ["2408:820c:342d:6e11:8bc:1591:873a:925c", "fe80::c78:e19b:a730:bbff"])
        XCTAssertEqual(map["192.168.31.42"], ["2408:820c:342d:6e11:8bc:1591:873a:925c"])
        XCTAssertNil(map["192.168.31.1"])
    }

    func testMergeEnrichmentFields() {
        let interface = makeInterface(gateway: "192.168.50.1")
        let ping: [UInt32: Double] = [IPv4.parse("192.168.50.20")!: 1.0]
        let bonjour = [
            BonjourRecord(
                ip: "192.168.50.20", serviceName: "Living Room", type: "_airplay._tcp", port: 7000,
                hostname: "LivingRoom.local", txt: ["model": "AppleTV14,1"]
            )
        ]
        let reverseDNS = ["192.168.50.20": "living-room", "192.168.50.30": "printer"]
        let netbios = [
            "192.168.50.20": NetBIOSInfo(name: "LIVINGROOM", domain: "WORKGROUP"),
            "192.168.50.30": NetBIOSInfo(name: "PRINTER", domain: nil)
        ]
        let ipv6 = [
            "192.168.50.20": ["fe80::1", "2408:820c::20", "fd00::20"],
            "192.168.50.30": ["fe80::2"],
            "192.168.50.99": ["fe80::99"] // not discovered: must not create a device
        ]
        let arp = [ARPEntry(ip: "192.168.50.30", mac: "D0:11:E5:00:00:30", interfaceName: "en0")]
        let devices = LANScanner.merge(
            interface: interface, localIPs: [], ping: ping, tcpResults: [], arpEntries: arp,
            bonjourRecords: bonjour, reverseDNS: reverseDNS, netbios: netbios, ipv6: ipv6
        )
        XCTAssertEqual(devices.map(\.ip), ["192.168.50.20", "192.168.50.30"])

        let tv = devices[0]
        XCTAssertEqual(tv.displayName, "Living Room")
        XCTAssertEqual(tv.mdnsName, "LivingRoom.local")
        XCTAssertEqual(tv.hostname, "LivingRoom.local")
        XCTAssertEqual(tv.dnsName, "living-room", "PTR name must be recorded even when Bonjour already named the host")
        XCTAssertEqual(tv.smbName, "LIVINGROOM")
        XCTAssertEqual(tv.smbDomain, "WORKGROUP")
        XCTAssertEqual(tv.identification, "Apple TV 4K (3rd generation) Wi-Fi + Ethernet")
        XCTAssertEqual(tv.kind, .tv)
        XCTAssertEqual(tv.ipv6LinkLocal, ["fe80::1"])
        XCTAssertEqual(tv.ipv6Global, ["2408:820c::20", "fd00::20"], "Global unicast sorts before unique-local")

        let printer = devices[1]
        XCTAssertEqual(printer.dnsName, "printer")
        XCTAssertEqual(printer.hostname, "printer", "PTR name fills the hostname when Bonjour has none")
        XCTAssertEqual(printer.smbName, "PRINTER")
        XCTAssertEqual(printer.displayName, "printer")
        XCTAssertEqual(printer.ipv6LinkLocal, ["fe80::2"])
        XCTAssertTrue(printer.ipv6Global.isEmpty)
    }

    func testDeviceIdentificationModelLookupAndTXTExtraction() {
        XCTAssertGreaterThan(DeviceIdentification.appleModelCount, 500)
        XCTAssertEqual(DeviceIdentification.marketingName(forModelIdentifier: "Mac16,10"), "Mac mini (M4, 2024)")
        XCTAssertEqual(DeviceIdentification.marketingName(forModelIdentifier: "AppleTV14,1"), "Apple TV 4K (3rd generation) Wi-Fi + Ethernet")
        XCTAssertEqual(DeviceIdentification.displayName(forRawModel: "TimeCapsule"), "AirPort Time Capsule")
        XCTAssertEqual(DeviceIdentification.displayName(forRawModel: "Chromecast"), "Chromecast")

        func service(_ type: String, _ txt: [String: String]) -> BonjourService {
            BonjourService(name: "Test", type: type, port: 0, hostname: nil, txt: txt)
        }
        XCTAssertEqual(
            DeviceIdentification.identification(from: [service("_airplay._tcp", ["model": "Mac16,10"])]),
            "Mac mini (M4, 2024)"
        )
        XCTAssertEqual(
            DeviceIdentification.identification(from: [service("_googlecast._tcp", ["md": "Chromecast"])]),
            "Chromecast"
        )
        XCTAssertEqual(
            DeviceIdentification.identification(from: [service("_ipp._tcp", ["ty": "Brother HL-L2350DW"])]),
            "Brother HL-L2350DW"
        )
        XCTAssertEqual(
            DeviceIdentification.identification(from: [service("_device-info._tcp", ["model": "TimeCapsule"])]),
            "AirPort Time Capsule"
        )
        XCTAssertNil(DeviceIdentification.identification(from: []))
        XCTAssertNotNil(DeviceIdentification.localMachineIdentification())
    }

    @MainActor
    func testCustomAliasPersistsAndClearResultsKeepsOptions() {
        let defaults = UserDefaults.standard
        let aliasKey = LANScannerViewModel.aliasesKey
        let localKey = LANScannerViewModel.includeLocalHostsKey
        let previousAliases = defaults.object(forKey: aliasKey)
        let previousLocal = defaults.object(forKey: localKey)
        defer {
            if let previousAliases { defaults.set(previousAliases, forKey: aliasKey) } else { defaults.removeObject(forKey: aliasKey) }
            if let previousLocal { defaults.set(previousLocal, forKey: localKey) } else { defaults.removeObject(forKey: localKey) }
        }
        defaults.removeObject(forKey: aliasKey)
        defaults.removeObject(forKey: localKey)

        let remote = DiscoveredDevice(
            ip: "192.168.50.1", macAddress: "D0:11:E5:AA:BB:CC", vendor: "Apple", hostname: "router",
            bonjourName: nil, openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [],
            lastSeen: Date(), isGateway: true
        )
        let scan = LANScanResult(
            devices: [remote], duration: 1, totalHosts: 254, arpDeviceCount: 0, bonjourRecordCount: 0,
            scannedAt: Date(), interface: makeInterface(gateway: "192.168.50.1")
        )
        let model = LANScannerViewModel()
        model.lastScan = scan
        model.devices = scan.devices
        model.selectedDeviceID = remote.ip

        model.renameDevice(remote.ip, to: "  客厅路由器  ")
        XCTAssertEqual(model.devices.first?.customName, "客厅路由器")
        XCTAssertEqual(model.devices.first?.displayName, "客厅路由器")
        XCTAssertEqual(model.selectedDevice?.displayName, "客厅路由器")
        let stored = defaults.dictionary(forKey: aliasKey) as? [String: String]
        XCTAssertEqual(stored?["mac:D0:11:E5:AA:BB:CC"], "客厅路由器", "Aliases are persisted keyed by MAC")

        // Empty name removes the alias and restores the discovered name.
        model.renameDevice(remote.ip, to: "   ")
        XCTAssertNil(model.devices.first?.customName)
        XCTAssertEqual(model.devices.first?.displayName, "router")
        XCTAssertTrue((defaults.dictionary(forKey: aliasKey) as? [String: String] ?? [:]).isEmpty)

        // Clear results drops the scan data and selection but keeps persisted options and aliases.
        model.renameDevice(remote.ip, to: "Office Router")
        model.includeLocalHosts = false
        model.clearResults()
        XCTAssertTrue(model.devices.isEmpty)
        XCTAssertNil(model.lastScan)
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.includeLocalHosts)
        XCTAssertFalse(defaults.bool(forKey: localKey))
        XCTAssertEqual((defaults.dictionary(forKey: aliasKey) as? [String: String])?["mac:D0:11:E5:AA:BB:CC"], "Office Router")
    }

    func testGatewayInferenceWithoutExplicitGateway() {
        let interface = makeInterface(gateway: nil)
        XCTAssertEqual(LANScanner.inferredGatewayIP(for: interface), "192.168.50.1")
        let devices = LANScanner.merge(
            interface: interface, localIPs: ["192.168.50.10"],
            ping: [IPv4.parse("192.168.50.1")!: 1.0], tcpResults: [], arpEntries: [], bonjourRecords: []
        )
        XCTAssertEqual(devices.first?.isGateway, true)
    }

    func testTargetConstruction() {
        let targets = PortTargetMatrix(
            hosts: [IPv4.parse("192.168.1.1")!, IPv4.parse("192.168.1.2")!],
            ports: [80, 443]
        )
        XCTAssertEqual(targets.count, 4)
        XCTAssertEqual(targets.first?.ip, "192.168.1.1")
        XCTAssertEqual(targets.first?.port, 80)
        XCTAssertEqual(targets.last?.ip, "192.168.1.2")
        XCTAssertEqual(targets.last?.port, 443)
    }

    func testDisplayNameFallsBackToUnknownForLongVendor() {
        let device = DiscoveredDevice(
            ip: "192.168.1.50", macAddress: "00:00:00:00:00:01",
            vendor: "Shenzhen Very Long Intelligent Technology Company Limited",
            hostname: nil, bonjourName: nil, openPorts: [], bonjourServices: [], latencyMS: nil,
            discoveryMethods: [.arp], lastSeen: Date(), isGateway: false
        )
        XCTAssertEqual(device.displayName, "未知设备")
    }

    func testDeviceKindHeuristics() {
        func kind(ports: [Int] = [], services: [String] = [], name: String = "", vendor: String? = nil, gateway: Bool = false) -> DeviceKind {
            let open = ports.map { OpenPort(port: $0, service: "", latencyMS: nil) }
            let bonjour = services.map { BonjourService(name: name, type: $0, port: 0, hostname: nil, txt: [:]) }
            let device = DiscoveredDevice(
                ip: "10.0.0.5", macAddress: nil, vendor: vendor, hostname: nil,
                bonjourName: name.isEmpty ? nil : name, openPorts: open, bonjourServices: bonjour,
                latencyMS: nil, discoveryMethods: [], lastSeen: Date(), isGateway: gateway
            )
            return device.kind
        }
        XCTAssertEqual(kind(gateway: true), .router)
        XCTAssertEqual(kind(ports: [9100]), .printer)
        XCTAssertEqual(kind(services: ["_ipp._tcp"], name: "Printer"), .printer)
        XCTAssertEqual(kind(services: ["_companion-link._tcp"], name: "我的 iPad"), .tablet)
        XCTAssertEqual(kind(services: ["_companion-link._tcp"], name: "iPhone 16"), .phone)
        XCTAssertEqual(kind(services: ["_googlecast._tcp"], name: "客厅电视"), .tv)
        XCTAssertEqual(kind(services: ["_raop._tcp"], name: "Living Room Speaker"), .speaker)
        XCTAssertEqual(kind(services: ["_smb._tcp"], name: "Homelab"), .nas)
        XCTAssertEqual(kind(ports: [3389]), .computer)
        XCTAssertEqual(kind(ports: [1883], name: "HomeBridge"), .iot)
        XCTAssertEqual(kind(ports: [12345], name: "Mystery"), .unknown)
    }
}
