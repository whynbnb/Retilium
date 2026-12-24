import XCTest
import Network
import dnssd
@testable import Retilium

final class RetiliumCoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // These assertions verify the Chinese strings; pin the language regardless of the host.
        L10n.apply(.chinese)
    }

    override func tearDown() {
        L10n.apply(.chinese)
        super.tearDown()
    }

    // MARK: IPv4

    func testIPv4NetworkMath() {
        let ip = IPv4.parse("192.168.31.83")!
        XCTAssertEqual(IPv4.string(ip), "192.168.31.83")
        XCTAssertNotNil(IPv4.parse("192.168.31.83"))
        XCTAssertNil(IPv4.parse("999.1.1.1"))
        XCTAssertEqual(IPv4.prefix(forMask: IPv4.mask(forPrefix: 24)), 24)
        let net = IPv4.network(ip: ip, prefix: 24)
        XCTAssertEqual(IPv4.string(net), "192.168.31.0")
        XCTAssertEqual(IPv4.string(IPv4.broadcast(ip: ip, prefix: 24)), "192.168.31.255")
        let range = IPv4.hostRange(ip: ip, prefix: 24)!
        XCTAssertEqual(IPv4.string(range.lowerBound), "192.168.31.1")
        XCTAssertEqual(IPv4.string(range.upperBound), "192.168.31.254")
        XCTAssertEqual(range.count, 254)
        XCTAssertEqual(IPv4.hostCount(prefix: 24), 254)
        XCTAssertEqual(IPv4.hostCount(prefix: 20), 4094)
        XCTAssertTrue(IPv4.contains(ip: ip, network: net, prefix: 24))
        XCTAssertFalse(IPv4.contains(ip: IPv4.parse("192.168.32.1")!, network: net, prefix: 24))
        XCTAssertTrue(IPv4.isPrivate(ip))
    }

    func testIPv4EdgePrefixes() {
        XCTAssertEqual(IPv4.mask(forPrefix: 0), 0)
        XCTAssertEqual(IPv4.mask(forPrefix: 32), UInt32.max)
        XCTAssertNil(IPv4.hostRange(ip: IPv4.parse("10.0.0.1")!, prefix: 31))
        XCTAssertNil(IPv4.hostRange(ip: IPv4.parse("10.0.0.1")!, prefix: 32))
        XCTAssertEqual(IPv4.hostCount(prefix: 30), 2)
    }

    // MARK: Port list parser

    func testPortListParserAcceptsListsAndRanges() throws {
        XCTAssertEqual(try PortListParser.parse("80,443, 8000-8003"), [80, 443, 8000, 8001, 8002, 8003])
        XCTAssertEqual(try PortListParser.parse("443，80；80"), [80, 443])
        XCTAssertEqual(try PortListParser.parse("1-3 5"), [1, 2, 3, 5])
    }

    func testPortListParserRejectsBadInput() {
        XCTAssertThrowsError(try PortListParser.parse("   "))
        XCTAssertThrowsError(try PortListParser.parse("abc"))
        XCTAssertThrowsError(try PortListParser.parse("0"))
        XCTAssertThrowsError(try PortListParser.parse("70000"))
        XCTAssertThrowsError(try PortListParser.parse("90-80"))
        XCTAssertThrowsError(try PortListParser.parse("80-90-100"))
    }

    func testPresetPortCounts() throws {
        XCTAssertEqual(try PortScanPreset.common.ports(customText: "").count, 64)
        XCTAssertEqual(try PortScanPreset.wellKnown.ports(customText: "").count, 1024)
        XCTAssertEqual(try PortScanPreset.extended.ports(customText: "").count, 10_000)
        XCTAssertEqual(try PortScanPreset.full.ports(customText: "").count, 65_535)
        XCTAssertEqual(try PortScanPreset.custom.ports(customText: "22,80").count, 2)
    }

    // MARK: lsof parsing

    func testLsofParsingKeepsListenersAndBoundUDP() {
        let sample = """
        p974
        R1
        crapportd
        Ltom
        f13
        PTCP
        n*:55564
        TST=LISTEN
        TQR=0
        f15
        PTCP
        n*:55564
        TST=LISTEN
        p1199
        R1
        cStocksWidget
        Ltom
        f17
        PTCP
        n192.168.31.83:57122->119.188.12.94:443
        TST=ESTABLISHED
        p2000
        R1
        cBetterDisplay
        Ltom
        f3
        PTCP
        n127.0.0.1:8080
        TST=LISTEN
        f4
        PTCP
        n[::1]:8080
        TST=LISTEN
        f5
        PTCP
        n*:8080
        TST=CLOSED
        p2001
        R1
        cmDNSResponder
        Lroot
        f9
        PUDP
        n*:5353
        f10
        PUDP
        n*:*
        f11
        PUDP
        n192.168.31.83:5353->224.0.0.251:5353
        """
        let entries = LocalPortService.parseLsof(sample, privileged: true)
        // TCP 55564 merged across two fds; 8080 binds two addresses; CLOSED and connected sockets dropped.
        XCTAssertEqual(entries.map(\.port), [5353, 8080, 55564])
        let tcp8080 = entries.first { $0.port == 8080 }!
        XCTAssertEqual(tcp8080.transport, .tcp)
        XCTAssertEqual(tcp8080.addresses, ["127.0.0.1", "::1"])
        XCTAssertEqual(tcp8080.processName, "BetterDisplay")
        XCTAssertEqual(tcp8080.pid, 2000)
        XCTAssertEqual(tcp8080.fileDescriptors, [3, 4])
        XCTAssertEqual(tcp8080.bindScopeLabel, "仅本机回环")
        let udp5353 = entries.first { $0.port == 5353 }!
        XCTAssertEqual(udp5353.fileDescriptors, [9])
        XCTAssertEqual(udp5353.bindScopeLabel, "所有接口（通配地址）")
        XCTAssertEqual(udp5353.transport, .udp)
        XCTAssertEqual(udp5353.user, "root")
        XCTAssertEqual(udp5353.addresses, ["*"])
        XCTAssertTrue(udp5353.isPrivilegedScan)
    }

    func testLocalEndpointParsing() {
        XCTAssertEqual(LocalPortService.parseLocalEndpoint("*:8080")?.host, "*")
        XCTAssertEqual(LocalPortService.parseLocalEndpoint("*:8080")?.port, 8080)
        XCTAssertEqual(LocalPortService.parseLocalEndpoint("127.0.0.1:3000")?.host, "127.0.0.1")
        XCTAssertEqual(LocalPortService.parseLocalEndpoint("[fe80::1]:5353")?.host, "fe80::1")
        XCTAssertEqual(LocalPortService.parseLocalEndpoint("[fe80::1]:5353")?.port, 5353)
        XCTAssertNil(LocalPortService.parseLocalEndpoint("*:*"))
    }

    // MARK: ARP parsing

    func testClassicARPOutputParsing() {
        let output = """
        ? (192.168.31.1) at 5c:2:1a:2b:3c:4d on en0 ifscope [ethernet]
        ? (192.168.31.83) at 0:11:22:33:44:55 on en0 ifscope permanent [ethernet]
        ? (192.168.31.200) at (incomplete) on en0 ifscope [ethernet]
        ? (224.0.0.251) at 1:0:5e:0:0:fb on en0 ifscope permanent [ethernet]
        """
        let entries = ARPService.parseARPOutput(output)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].ip, "192.168.31.1")
        XCTAssertEqual(entries[0].mac, "5C:02:1A:2B:3C:4D")
        XCTAssertEqual(entries[0].interfaceName, "en0")
        XCTAssertEqual(entries[1].mac, "00:11:22:33:44:55")
    }

    func testTabularARPOutputParsingAndNormalization() {
        let output = """
        Neighbor                Linklayer Address Expire(O) Expire(I)          Netif Refs Prbs
        192.168.31.1            5c:2:1a:2b:3c:4d 1199s      0s                en0   3    0
        not-an-ip               aa:bb:cc:dd:ee:ff 0s        0s                en0   1    0
        """
        let entries = ARPService.parseARPOutput(output)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].mac, "5C:02:1A:2B:3C:4D")
        XCTAssertEqual(ARPService.normalizeMAC("0:1:2:3:4:5"), "00:01:02:03:04:05")
        XCTAssertNil(ARPService.normalizeMAC("zz:11:22:33:44:55"))
        XCTAssertFalse(ARPService.isValidUnicastMAC("01:00:5E:00:00:FB"))
    }

    // MARK: OUI / Bonjour / Report

    func testOUILookup() {
        XCTAssertEqual(OUIStore.vendor(forMAC: "D0:11:E5:79:F0:7D"), "Apple")
        XCTAssertEqual(OUIStore.vendor(forMAC: "d0-11-e5-79-f0-7d"), "Apple")
        XCTAssertNil(OUIStore.vendor(forMAC: "not a mac"))
        XCTAssertGreaterThan(OUIStore.prefixCount, 1000)
    }

    func testBonjourTypeNormalization() {
        XCTAssertEqual(BonjourDiscovery.normalizeType("_airplay._tcp.local."), "_airplay._tcp")
        XCTAssertEqual(BonjourDiscovery.normalizeType("_ssh._tcp."), "_ssh._tcp")
        XCTAssertEqual(PortCatalog.bonjourTypeLabel("_airplay._tcp"), "AirPlay 投屏")
        XCTAssertEqual(PortCatalog.bonjourTypeLabel("_custom._tcp"), "custom")
    }

    func testTXTRecordParsing() {
        // "model=Macmini9,1" + "md=Mac mini"
        let first = Array("model=Macmini9,1".utf8)
        let second = Array("md=Mac mini".utf8)
        let parts: [UInt8] = [UInt8(first.count)] + first + [UInt8(second.count)] + second
        let parsed = parts.withUnsafeBufferPointer { buffer in
            BonjourDiscovery.parseTXT(buffer.baseAddress, length: buffer.count)
        }
        XCTAssertEqual(parsed["model"], "Macmini9,1")
        XCTAssertEqual(parsed["md"], "Mac mini")
    }

    func testDeviceNameAndKindInference() {
        let device = DiscoveredDevice(
            ip: "192.168.31.250",
            macAddress: nil,
            vendor: nil,
            hostname: "hakuakiratekiiPad.local",
            bonjourName: "白彬的iPad",
            openPorts: [],
            bonjourServices: [BonjourService(name: "白彬的iPad", type: "_companion-link._tcp", port: 49155, hostname: "hakuakiratekiiPad.local", txt: [:])],
            latencyMS: nil,
            discoveryMethods: [.bonjour],
            lastSeen: Date(),
            isGateway: false
        )
        XCTAssertEqual(device.displayName, "白彬的iPad")
        XCTAssertEqual(device.kind, .tablet)
    }

    func testRAOPNameCleaning() {
        let service = BonjourService(name: "CEBA71278377@Mac mini", type: "_raop._tcp", port: 7000, hostname: "Mac-mini.local", txt: [:])
        XCTAssertEqual(service.cleanedName, "Mac mini")
        XCTAssertEqual(PortCatalog.bonjourTypeLabel(service.type), "AirPlay 音频")
    }

    func testReportEscapingAndGeneration() {
        XCTAssertEqual(ReportBuilder.escape("<b>&\"x\"</b>"), "&lt;b&gt;&amp;&quot;x&quot;&lt;/b&gt;")
        var input = ReportInput(
            system: nil, lanInterfaceTitle: nil, lanSubnet: nil, lanDevices: [], lanScannedAt: nil,
            lanDuration: nil, localPorts: [], portsPrivileged: false, portsScannedAt: nil,
            wifiCurrent: nil, wifiNetworks: [], wifiScannedAt: nil, bleDevices: []
        )
        input.lanDevices = [DiscoveredDevice(
            ip: "192.168.31.10", macAddress: "D0:11:E5:00:00:01", vendor: "Apple", hostname: nil,
            bonjourName: "<script>alert(1)</script>", openPorts: [OpenPort(port: 445, service: "SMB", latencyMS: 1.2)],
            bonjourServices: [], latencyMS: 2.0, discoveryMethods: [.arp, .tcp], lastSeen: Date(), isGateway: false
        )]
        let html = ReportBuilder.buildHTML(input)
        XCTAssertTrue(html.contains("Retilium 网络诊断报告"))
        XCTAssertFalse(html.contains("<script>alert(1)</script>"))
        XCTAssertTrue(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        XCTAssertTrue(html.contains("445 SMB"))
    }

    func testScanProfilePortListsAreUniqueAndValid() {
        for profile in ScanProfile.allCases {
            let ports = profile.discoveryPorts
            XCTAssertEqual(ports.count, Set(ports).count, "duplicate discovery ports in \(profile)")
            XCTAssertTrue(ports.allSatisfy { (1...65535).contains($0) })
        }
        XCTAssertLessThan(ScanProfile.quick.discoveryPorts.count, ScanProfile.balanced.discoveryPorts.count)
        XCTAssertLessThan(ScanProfile.balanced.discoveryPorts.count, ScanProfile.deep.discoveryPorts.count)
    }

    func testSignalQualityBuckets() {
        XCTAssertEqual(SignalQuality.label(forRSSI: -42), "极佳")
        XCTAssertEqual(SignalQuality.label(forRSSI: -65), "良好")
        XCTAssertEqual(SignalQuality.label(forRSSI: -95), "很弱")
        XCTAssertEqual(SignalQuality.bars(forRSSI: -50), 4)
        XCTAssertEqual(SignalQuality.bars(forRSSI: -95), 0)
        XCTAssertEqual(WiFiChannelInfo.frequencyMHz(channel: 6, band: "2.4 GHz"), 2437)
        XCTAssertEqual(WiFiChannelInfo.frequencyMHz(channel: 36, band: "5 GHz"), 5180)
        XCTAssertEqual(WiFiChannelInfo.frequencyMHz(channel: 1, band: "6 GHz"), 5955)
    }

    func testCStringBufferDecodingStopsAtFirstNullByte() {
        XCTAssertEqual(String(cBuffer: [CChar]("Retilium".utf8.map { CChar(bitPattern: $0) })), "Retilium")
        // Trailing zeros and stale bytes after the terminator are ignored.
        let terminated = [CChar]("en0".utf8.map { CChar(bitPattern: $0) }) + [0, 65, 66]
        XCTAssertEqual(String(cBuffer: terminated), "en0")
        // UTF-8 multibyte characters survive the signed CChar round trip.
        let utf8 = "局域网".utf8.map { CChar(bitPattern: $0) }
        XCTAssertEqual(String(cBuffer: utf8 + [0]), "局域网")
        // Buffers without a terminator decode fully; empty buffers decode to an empty string.
        XCTAssertEqual(String(cBuffer: [CChar]("ok".utf8.map { CChar(bitPattern: $0) })), "ok")
        XCTAssertEqual(String(cBuffer: []), "")
        XCTAssertEqual(String(cBuffer: [0, 0]), "")
    }

    func testCompactStringMapValidatesAndLooksUpBinaryTable() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "oui", withExtension: "bin"))
        let data = try Data(contentsOf: url)
        let map = try XCTUnwrap(CompactStringMap(data: data))
        XCTAssertEqual(map.count, OUIStore.prefixCount)
        XCTAssertGreaterThan(map.count, 40_000)
        XCTAssertEqual(map.value(forKey: "D011E5"), "Apple")
        XCTAssertNil(map.value(forKey: "d011e5"), "The raw table is case-sensitive; OUIStore normalizes")
        XCTAssertNil(map.value(forKey: "FFFFFF"))
        XCTAssertNil(map.value(forKey: ""))
        XCTAssertEqual(OUIStore.vendor(prefix: "d011e5"), "Apple")

        // Corrupt, truncated and empty payloads are rejected without trapping.
        XCTAssertNil(CompactStringMap(data: Data()))
        XCTAssertNil(CompactStringMap(data: data.prefix(data.count - 12)))
        var badMagic = data
        badMagic[0] = 0
        XCTAssertNil(CompactStringMap(data: badMagic))
        var truncatedCount = data.prefix(6)
        truncatedCount.append(contentsOf: [0xFF, 0xFF, 0xFF, 0x7F])
        XCTAssertNil(CompactStringMap(data: Data(truncatedCount)))
    }

    func testPortTargetFormatsAddressOnDemand() {
        let target = PortTarget(ipValue: IPv4.parse("192.168.31.20")!, port: 443)
        XCTAssertEqual(target.ip, "192.168.31.20")
        XCTAssertEqual(target, PortTarget(ipValue: IPv4.parse("192.168.31.20")!, port: 443))
        XCTAssertNotEqual(target, PortTarget(ipValue: IPv4.parse("192.168.31.20")!, port: 80))
        XCTAssertEqual(target.port, 443)
    }
}


@MainActor
final class LocalizationAndSettingsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.apply(.chinese)
    }

    override func tearDown() {
        L10n.apply(.chinese)
        super.tearDown()
    }

    func testLanguageSwitchesBetweenChineseAndEnglish() {
        L10n.apply(.chinese)
        XCTAssertEqual(L("你好", "Hello"), "你好")
        XCTAssertEqual(PortCatalog.bonjourTypeLabel("_airplay._tcp"), "AirPlay 投屏")
        XCTAssertEqual(SignalQuality.label(forRSSI: -42), "极佳")
        XCTAssertEqual(DeviceKind.router.label, "路由器 / 网关")
        XCTAssertEqual(ScanProfile.quick.title, "极速")

        L10n.apply(.english)
        XCTAssertEqual(L("你好", "Hello"), "Hello")
        XCTAssertEqual(PortCatalog.bonjourTypeLabel("_airplay._tcp"), "AirPlay Screen")
        XCTAssertEqual(SignalQuality.label(forRSSI: -42), "Excellent")
        XCTAssertEqual(DeviceKind.router.label, "Router / Gateway")
        XCTAssertEqual(ScanProfile.quick.title, "Quick")
        XCTAssertEqual(ScanProfile.balanced.subtitle, "~4–5 s · Recommended")
        XCTAssertEqual(PortCatalog.serviceName(for: 548), "AFP File Sharing")
        XCTAssertEqual(BluetoothCatalog.serviceName(uuid: "0000180F-0000-1000-8000-00805F9B34FB"), "Battery (0x180F)")
        XCTAssertEqual(DurationFormatter.uptime(3660), "1h 1m")
        XCTAssertEqual(TimestampFormatter.relative(Date(timeIntervalSinceNow: -120), now: Date()), "2m ago")
        XCTAssertEqual(PortScanPreset.full.title, "All Ports")
    }

    func testEnglishReportTitleAndContent() {
        L10n.apply(.english)
        let input = ReportInput(
            system: nil, lanInterfaceTitle: nil, lanSubnet: nil, lanDevices: [], lanScannedAt: nil,
            lanDuration: nil, localPorts: [], portsPrivileged: false, portsScannedAt: nil,
            wifiCurrent: nil, wifiNetworks: [], wifiScannedAt: nil, bleDevices: []
        )
        let html = ReportBuilder.buildHTML(input)
        XCTAssertTrue(html.contains("Retilium Network Diagnostics Report"))
        XCTAssertTrue(html.contains("Network Overview"))
        XCTAssertTrue(html.contains("lang=\"en\""))
        XCTAssertFalse(html.contains("网络概览"))
    }

    func testWiFiAuthorizationStatusMapping() {
        let model = WiFiViewModel()
        model.locationStatus = .authorizedAlways
        XCTAssertTrue(model.isLocationAuthorized)
        XCTAssertFalse(model.isLocationDenied)

        model.locationStatus = .denied
        XCTAssertFalse(model.isLocationAuthorized)
        XCTAssertTrue(model.isLocationDenied)

        model.locationStatus = .restricted
        XCTAssertFalse(model.isLocationAuthorized)
        XCTAssertTrue(model.isLocationDenied)

        model.locationStatus = .notDetermined
        XCTAssertFalse(model.isLocationAuthorized)
        XCTAssertFalse(model.isLocationDenied)
    }

    func testLocalNetworkPermissionRecognizesPolicyDeniedErrors() {
        XCTAssertTrue(LocalNetworkPermission.isPolicyDenied(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))))
        XCTAssertFalse(LocalNetworkPermission.isPolicyDenied(.dns(DNSServiceErrorType(kDNSServiceErr_NoSuchRecord))))
        XCTAssertTrue(LocalNetworkPermission.isPolicyDenied(.posix(.EPERM)))
        XCTAssertTrue(LocalNetworkPermission.isPolicyDenied(.posix(.EACCES)))
        XCTAssertFalse(LocalNetworkPermission.isPolicyDenied(.posix(.ECONNREFUSED)))
        XCTAssertFalse(LocalNetworkPermission.isPolicyDenied(.dns(DNSServiceErrorType(kDNSServiceErr_Timeout))))
    }

    func testWakeOnLANPacketAndNormalization() {
        XCTAssertEqual(WakeOnLAN.normalizedMAC("aa:bb:cc:dd:ee:ff"), "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(WakeOnLAN.normalizedMAC("aa-bb-cc-dd-ee-ff"), "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(WakeOnLAN.normalizedMAC("aabb.ccdd.eeff"), "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(WakeOnLAN.normalizedMAC("aabbccddeeff"), "AA:BB:CC:DD:EE:FF")
        // Multicast, all-zero and malformed inputs are rejected.
        XCTAssertNil(WakeOnLAN.normalizedMAC("01:00:5e:00:00:01"))
        XCTAssertNil(WakeOnLAN.normalizedMAC("00:00:00:00:00:00"))
        XCTAssertNil(WakeOnLAN.normalizedMAC("AA:BB:CC"))
        XCTAssertNil(WakeOnLAN.normalizedMAC("ZZ:BB:CC:DD:EE:FF"))

        let packet = WakeOnLAN.magicPacket(forMAC: "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(packet?.count, 102)
        XCTAssertEqual(Array(packet!.prefix(6)), [UInt8](repeating: 0xFF, count: 6))
        for index in 0..<16 {
            let offset = 6 + index * 6
            XCTAssertEqual(Array(packet![offset..<(offset + 6)]), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
        }
        XCTAssertNil(WakeOnLAN.magicPacket(forMAC: "not-a-mac"))

        XCTAssertEqual(
            WakeOnLAN.broadcastTargets(forIP: "192.168.31.42", prefixLength: 24),
            ["255.255.255.255", "192.168.31.255", "192.168.31.42"]
        )
        XCTAssertEqual(WakeOnLAN.broadcastTargets(forIP: nil, prefixLength: nil), ["255.255.255.255"])
    }

    func testDeviceActionLinks() {
        func makeDevice(ip: String, ports: [Int]) -> DiscoveredDevice {
            DiscoveredDevice(
                ip: ip, macAddress: "AA:BB:CC:DD:EE:FF", vendor: "Test", hostname: "host",
                bonjourName: nil,
                openPorts: ports.map { OpenPort(port: $0, service: "", latencyMS: nil) },
                bonjourServices: [], latencyMS: 1.0, discoveryMethods: [.tcp], lastSeen: Date(), isGateway: false
            )
        }
        XCTAssertEqual(DeviceActionLinks.webURL(for: makeDevice(ip: "192.168.31.10", ports: [80]))?.absoluteString, "http://192.168.31.10")
        XCTAssertEqual(DeviceActionLinks.webURL(for: makeDevice(ip: "192.168.31.10", ports: [80, 443]))?.absoluteString, "https://192.168.31.10")
        XCTAssertEqual(DeviceActionLinks.webURL(for: makeDevice(ip: "192.168.31.10", ports: [8080]))?.absoluteString, "http://192.168.31.10:8080")
        XCTAssertEqual(DeviceActionLinks.webURL(for: makeDevice(ip: "192.168.31.10", ports: [8443]))?.absoluteString, "https://192.168.31.10:8443")
        XCTAssertNil(DeviceActionLinks.webURL(for: makeDevice(ip: "192.168.31.10", ports: [22])))

        XCTAssertEqual(DeviceActionLinks.fileShareURL(for: makeDevice(ip: "192.168.31.10", ports: [445]))?.absoluteString, "smb://192.168.31.10")
        XCTAssertEqual(DeviceActionLinks.fileShareURL(for: makeDevice(ip: "192.168.31.10", ports: [548]))?.absoluteString, "afp://192.168.31.10")
        XCTAssertNil(DeviceActionLinks.fileShareURL(for: makeDevice(ip: "192.168.31.10", ports: [80])))
        XCTAssertEqual(DeviceActionLinks.sshCommand(for: makeDevice(ip: "192.168.31.10", ports: [22])), "ssh 192.168.31.10")

        let summary = DeviceActionLinks.summary(for: makeDevice(ip: "192.168.31.10", ports: [22, 445]))
        XCTAssertTrue(summary.contains("192.168.31.10"))
        XCTAssertTrue(summary.contains("AA:BB:CC:DD:EE:FF"))
        XCTAssertTrue(summary.contains("22, 445"))
    }

    func testNetworkThroughputDeltaAndRates() {
        XCTAssertEqual(NetworkThroughput.counterDelta(previous: 100, current: 350), 250)
        XCTAssertEqual(NetworkThroughput.counterDelta(previous: 100, current: 100), 0)
        // 32-bit counter wrap: modulus - 10 → 20 crosses zero by 30 bytes.
        XCTAssertEqual(NetworkThroughput.counterDelta(previous: NetworkThroughput.counterModulus - 10, current: 20), 30)
        // Counter reset (large backwards jump) is treated as zero rather than a huge burst.
        XCTAssertEqual(NetworkThroughput.counterDelta(previous: 1_000_000, current: 5), 0)

        let before: [String: InterfaceByteCounters] = [
            "en0": .init(received: 1_000, sent: 500),
            "en1": .init(received: 200, sent: 100)
        ]
        let after: [String: InterfaceByteCounters] = [
            "en0": .init(received: 3_000, sent: 1_500),
            "en1": .init(received: 600, sent: 100),
            "utun9": .init(received: 9_999, sent: 9_999)
        ]
        let rates = NetworkThroughput.rates(previous: before, current: after, elapsed: 2)
        XCTAssertEqual(rates.download, 1_200, accuracy: 0.001) // (2000 + 400) / 2
        XCTAssertEqual(rates.upload, 500, accuracy: 0.001) // (1000 + 0) / 2
        XCTAssertEqual(NetworkThroughput.rates(previous: before, current: after, elapsed: 0).download, 0)

        // Live read should not fail and should return finite aggregate counters.
        let aggregate = NetworkThroughput.readAggregateCounters()
        XCTAssertGreaterThan(aggregate.received, 0)

        XCTAssertEqual(ByteFormatter.rate(0), "0 B/s")
        XCTAssertEqual(ByteFormatter.rate(512), "512 B/s")
        XCTAssertEqual(ByteFormatter.rate(1024), "1.00 KB/s")
        XCTAssertEqual(ByteFormatter.rate(12.4 * 1024), "12.4 KB/s")
        XCTAssertEqual(ByteFormatter.rate(125 * 1024), "125 KB/s")
        XCTAssertEqual(ByteFormatter.rate(1.25 * 1024 * 1024), "1.25 MB/s")
    }

    @MainActor
    func testThroughputMonitorEstablishesBaselineAndKeepsHistory() {
        let monitor = NetworkThroughputMonitor(maxSamples: 3)
        let start = Date(timeIntervalSince1970: 1_000)
        var rx: UInt64 = 1_000
        var tx: UInt64 = 500

        monitor.record(counters: ["en0": .init(received: rx, sent: tx)], at: start)
        XCTAssertFalse(monitor.hasSample)
        XCTAssertTrue(monitor.history.isEmpty)

        for step in 1...5 {
            rx += 2_048
            tx += 1_024
            monitor.record(
                counters: ["en0": .init(received: rx, sent: tx)],
                at: start.addingTimeInterval(Double(step))
            )
        }
        XCTAssertTrue(monitor.hasSample)
        XCTAssertEqual(monitor.downloadBytesPerSecond, 2_048, accuracy: 0.001)
        XCTAssertEqual(monitor.uploadBytesPerSecond, 1_024, accuracy: 0.001)
        XCTAssertEqual(monitor.history.count, 3)

        // A long pause re-baselines instead of reporting an averaged burst.
        monitor.record(
            counters: ["en0": .init(received: rx + 100_000, sent: tx + 100_000)],
            at: start.addingTimeInterval(20)
        )
        XCTAssertEqual(monitor.history.count, 3)
        XCTAssertEqual(monitor.downloadBytesPerSecond, 2_048, accuracy: 0.001)

        monitor.reset()
        XCTAssertFalse(monitor.hasSample)
        XCTAssertTrue(monitor.history.isEmpty)
    }

    func testLANExportCSVAndJSON() throws {
        L10n.apply(.english)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        var deviceA = DiscoveredDevice(
            ip: "192.168.31.20", macAddress: "AA:BB:CC:DD:EE:20", vendor: "Acme, Inc.", hostname: "nas",
            bonjourName: "My \"NAS\"", openPorts: [
                OpenPort(port: 445, service: "microsoft-ds", latencyMS: 1.5),
                OpenPort(port: 22, service: "ssh", latencyMS: 0.8)
            ],
            bonjourServices: [
                BonjourService(name: "My NAS", type: "_smb._tcp", port: 445, hostname: "nas.local", txt: ["model": "X1"])
            ],
            latencyMS: 1.5, discoveryMethods: [.tcp, .arp], lastSeen: when, isGateway: false
        )
        deviceA.customName = "Home, \"NAS\""
        deviceA.dnsName = "nas.lan"
        deviceA.smbName = "NAS"
        deviceA.smbDomain = "WORKGROUP"
        deviceA.identification = "Mac16,10"
        deviceA.ipv6LinkLocal = ["fe80::1"]
        deviceA.icmpLatencyMS = 2.0
        deviceA.tcpLatencyMS = 0.8

        let deviceB = DiscoveredDevice(
            ip: "192.168.31.1", macAddress: nil, vendor: nil, hostname: nil, bonjourName: nil,
            openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [.icmp],
            lastSeen: when, isGateway: true
        )
        let interface = LANInterface(
            name: "en0", displayName: "Ethernet",
            network: IPv4Network(address: IPv4.parse("192.168.31.42")!, netmask: IPv4.mask(forPrefix: 24), prefixLength: 24),
            macAddress: "AA:BB:CC:DD:EE:42", index: 1, isPrimary: true, gateway: "192.168.31.1"
        )

        let csv = LANExporter.csv(devices: [deviceA, deviceB], scannedAt: when, interface: interface)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Name,Custom Name,IP,"))
        let rows = csv.split(separator: "\r\n", omittingEmptySubsequences: true)
        XCTAssertEqual(rows.count, 3)
        // Sorted by IP: gateway first, then the NAS.
        XCTAssertTrue(rows[1].contains(",192.168.31.1,"))
        XCTAssertTrue(rows[2].contains("\"Home, \"\"NAS\"\"\""))
        XCTAssertTrue(rows[2].contains("\"Acme, Inc.\""))
        XCTAssertTrue(rows[2].contains("22 (ssh); 445 (microsoft-ds)"))
        XCTAssertTrue(rows[2].contains("_smb._tcp|My NAS|445"))
        XCTAssertTrue(rows[2].contains("ARP; TCP"))
        XCTAssertTrue(rows[2].hasSuffix(",false,false,,\(when.ISO8601Format())"))
        XCTAssertEqual(LANExporter.escapeCSV("plain"), "plain")
        XCTAssertEqual(LANExporter.escapeCSV("a\nb"), "\"a\nb\"")

        let data = try LANExporter.jsonData(devices: [deviceA, deviceB], scannedAt: when, interface: interface, generatedAt: when)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["device_count"] as? Int, 2)
        let exported = try XCTUnwrap(json["devices"] as? [[String: Any]])
        XCTAssertEqual(exported.first?["ip"] as? String, "192.168.31.1")
        XCTAssertEqual(exported.first?["is_gateway"] as? Bool, true)
        let nas = try XCTUnwrap(exported.last)
        XCTAssertEqual(nas["name"] as? String, "Home, \"NAS\"")
        XCTAssertEqual(nas["custom_name"] as? String, "Home, \"NAS\"")
        XCTAssertEqual(nas["dns_name"] as? String, "nas.lan")
        XCTAssertEqual(nas["smb_domain"] as? String, "WORKGROUP")
        XCTAssertEqual(nas["discovery_methods"] as? [String], ["ARP", "TCP"])
        XCTAssertEqual((nas["open_ports"] as? [[String: Any]])?.first?["port"] as? Int, 22)
        XCTAssertEqual((json["interface"] as? [String: Any])?["cidr"] as? String, "192.168.31.42/24")
        let document = try JSONDecoder.iso8601.decode(LANExportDocument.self, from: data)
        XCTAssertEqual(document.devices.count, 2)
        XCTAssertEqual(document.generated_at, when)
        L10n.apply(.chinese)
    }

    func testDeviceHistoryTracksNewReturningPortsAndOffline() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        func makeDevice(ip: String, mac: String?, hostname: String, ports: [Int] = []) -> DiscoveredDevice {
            DiscoveredDevice(
                ip: ip, macAddress: mac, vendor: "Apple", hostname: hostname, bonjourName: nil,
                openPorts: ports.map { OpenPort(port: $0, service: "", latencyMS: nil) },
                bonjourServices: [], latencyMS: nil, discoveryMethods: [], lastSeen: t0, isGateway: false
            )
        }
        let keyA = "mac:AA:BB:CC:00:00:01"
        let keyB = "mac:AA:BB:CC:00:00:02"
        let keyC = "mac:AA:BB:CC:00:00:03"
        let a = makeDevice(ip: "192.168.1.10", mac: "AA:BB:CC:00:00:01", hostname: "alpha", ports: [22])
        let b = makeDevice(ip: "192.168.1.11", mac: "AA:BB:CC:00:00:02", hostname: "beta")
        let c = makeDevice(ip: "192.168.1.12", mac: "AA:BB:CC:00:00:03", hostname: "gamma")

        let first = DeviceHistory.update(history: [:], devices: [a, b], previousScanKeys: [], subnet: "192.168.1.0/24", now: t0)
        XCTAssertEqual(first.newKeys, [keyA, keyB])
        XCTAssertTrue(first.returningKeys.isEmpty)
        XCTAssertTrue(first.offline.isEmpty)
        XCTAssertEqual(first.records[keyA]?.seenCount, 1)
        XCTAssertEqual(first.records[keyA]?.firstSeen, t0)
        XCTAssertEqual(first.currentKeys, [keyA, keyB])

        // Second scan: beta disappears, gamma appears, alpha opens port 445 and is renamed.
        var a2 = makeDevice(ip: "192.168.1.10", mac: "AA:BB:CC:00:00:01", hostname: "alpha-renamed", ports: [22, 445])
        a2.customName = "Alpha NAS"
        let second = DeviceHistory.update(history: first.records, devices: [a2, c], previousScanKeys: first.currentKeys, subnet: "192.168.1.0/24", now: t0.addingTimeInterval(60))
        XCTAssertEqual(second.newKeys, [keyC])
        XCTAssertTrue(second.returningKeys.isEmpty, "alpha was in the previous scan, so it is known rather than returning")
        XCTAssertEqual(second.addedPorts[keyA], [445])
        XCTAssertEqual(second.offline.map(\.key), [keyB])
        XCTAssertEqual(second.records[keyA]?.seenCount, 2)
        XCTAssertEqual(second.records[keyA]?.firstSeen, t0)
        XCTAssertEqual(second.records[keyA]?.lastSeen, t0.addingTimeInterval(60))
        XCTAssertEqual(second.records[keyA]?.openPorts, [22, 445])
        XCTAssertEqual(second.records[keyA]?.name, "Alpha NAS")
        XCTAssertEqual(second.records[keyB]?.seenCount, 1)
        XCTAssertNil(second.addedPorts[keyC])

        // Third scan: beta comes back after being absent for one scan.
        let third = DeviceHistory.update(history: second.records, devices: [a2, b, c], previousScanKeys: second.currentKeys, subnet: "192.168.1.0/24", now: t0.addingTimeInterval(120))
        XCTAssertEqual(third.returningKeys, [keyB])
        XCTAssertTrue(third.newKeys.isEmpty)
        XCTAssertTrue(third.offline.isEmpty)
        XCTAssertNil(third.addedPorts[keyA], "Ports already recorded last time are not new again")
        XCTAssertEqual(third.records[keyB]?.seenCount, 2)

        // Offline detection is scoped to the scanned subnet.
        let otherSubnet = DeviceHistory.update(history: second.records, devices: [a2], previousScanKeys: second.currentKeys, subnet: "10.0.0.0/24", now: t0.addingTimeInterval(180))
        XCTAssertTrue(otherSubnet.offline.isEmpty)

        // A fresh scan without previous keys never marks existing devices as returning.
        let afterClear = DeviceHistory.update(history: second.records, devices: [b], previousScanKeys: [], subnet: "192.168.1.0/24", now: t0.addingTimeInterval(240))
        XCTAssertTrue(afterClear.returningKeys.isEmpty)
        XCTAssertTrue(afterClear.newKeys.isEmpty)
        XCTAssertEqual(afterClear.offline.map(\.key).sorted(), [keyA, keyC])

        // History size is capped by most-recently-seen records.
        let capped = DeviceHistory.update(history: third.records, devices: [a2, b, c], previousScanKeys: third.currentKeys, subnet: "192.168.1.0/24", now: t0.addingTimeInterval(300), maxRecords: 2)
        XCTAssertEqual(capped.records.count, 2)

        let forgotten = DeviceHistory.forgetting(keyB, in: third.records)
        XCTAssertNil(forgotten[keyB])
        XCTAssertEqual(forgotten.count, 2)
    }

    func testDeviceHistoryStoreRoundTrip() {
        let suiteName = "RetiliumTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertTrue(DeviceHistoryStore.load(from: defaults).isEmpty)

        let record = KnownDeviceRecord(
            key: "mac:AA:BB:CC:DD:EE:FF", name: "NAS", lastIP: "192.168.31.9",
            macAddress: "AA:BB:CC:DD:EE:FF", vendor: "Acme",
            firstSeen: Date(timeIntervalSince1970: 1_700_000_000),
            lastSeen: Date(timeIntervalSince1970: 1_700_000_100),
            seenCount: 3, openPorts: [22, 445], subnet: "192.168.31.0/24"
        )
        DeviceHistoryStore.save([record.key: record], to: defaults)
        XCTAssertEqual(DeviceHistoryStore.load(from: defaults), [record.key: record])
        DeviceHistoryStore.clear(from: defaults)
        XCTAssertTrue(DeviceHistoryStore.load(from: defaults).isEmpty)
    }

    func testAutoScanIntervalAndLANChangeSummary() {
        XCTAssertEqual(AutoScanInterval.thirtySeconds.seconds, 30)
        XCTAssertEqual(AutoScanInterval.oneMinute.seconds, 60)
        XCTAssertEqual(AutoScanInterval.fiveMinutes.seconds, 300)
        XCTAssertEqual(AutoScanInterval(rawValue: 60), .oneMinute)
        XCTAssertNil(AutoScanInterval(rawValue: 45))

        func makeDevice(ip: String, mac: String, hostname: String, isLocal: Bool = false) -> DiscoveredDevice {
            DiscoveredDevice(
                ip: ip, macAddress: mac, vendor: nil, hostname: hostname, bonjourName: nil,
                openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [],
                lastSeen: Date(), isGateway: false, isLocal: isLocal
            )
        }
        let a = makeDevice(ip: "192.168.1.10", mac: "AA:BB:CC:00:00:01", hostname: "alpha")
        let b = makeDevice(ip: "192.168.1.11", mac: "AA:BB:CC:00:00:02", hostname: "beta")
        let local = makeDevice(ip: "192.168.1.50", mac: "AA:BB:CC:00:00:50", hostname: "mymac", isLocal: true)
        let keyA = a.aliasKey
        let keyB = b.aliasKey
        let keyLocal = local.aliasKey

        // No baseline yet → nothing reported.
        XCTAssertTrue(LANChangeSummary.compare(previousKeys: [], devices: [a, b], addedPorts: [keyA: [445]]).isEmpty)
        // Only appeared devices and newly opened ports on previously seen devices are reported.
        let summary = LANChangeSummary.compare(
            previousKeys: [keyA],
            devices: [a, b, local],
            addedPorts: [keyA: [445, 139], keyB: [80], keyLocal: [22]]
        )
        XCTAssertEqual(summary.appeared, ["beta"])
        XCTAssertEqual(summary.portChanges, [.init(device: "alpha", ports: [139, 445])])
        XCTAssertFalse(summary.isEmpty)
        XCTAssertFalse(summary.title.isEmpty)
        XCTAssertTrue(summary.body.contains("beta"))
        XCTAssertTrue(summary.body.contains("alpha"))
        XCTAssertTrue(summary.body.contains("139, 445"))
        XCTAssertFalse(summary.body.contains("mymac"))

        let none = LANChangeSummary.compare(previousKeys: [keyA, keyB, keyLocal], devices: [a, b, local], addedPorts: [:])
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(none.body, "")
    }

    @MainActor
    func testWatchModeSettingsPersist() {
        let defaults = UserDefaults.standard
        let keys = [
            LANScannerViewModel.autoScanEnabledKey,
            LANScannerViewModel.autoScanIntervalKey,
            LANScannerViewModel.notifyChangesKey
        ]
        let backup = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, backup) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        for key in keys { defaults.removeObject(forKey: key) }

        let first = LANScannerViewModel()
        XCTAssertFalse(first.autoScanEnabled, "Watch mode is off by default")
        XCTAssertTrue(first.notifyOnChanges, "Change notifications default to on when watch mode is enabled")
        XCTAssertEqual(first.autoScanInterval, .oneMinute)
        first.notificationAuthorizationRequester = { true }

        first.autoScanInterval = .thirtySeconds
        first.notifyOnChanges = false
        XCTAssertEqual(defaults.integer(forKey: LANScannerViewModel.autoScanIntervalKey), 30)
        XCTAssertFalse(defaults.bool(forKey: LANScannerViewModel.notifyChangesKey))

        first.autoScanEnabled = true
        XCTAssertTrue(defaults.bool(forKey: LANScannerViewModel.autoScanEnabledKey))
        let restored = LANScannerViewModel()
        XCTAssertTrue(restored.autoScanEnabled)
        XCTAssertEqual(restored.autoScanInterval, .thirtySeconds)
        XCTAssertFalse(restored.notifyOnChanges)

        first.autoScanEnabled = false
        XCTAssertFalse(defaults.bool(forKey: LANScannerViewModel.autoScanEnabledKey))
    }

    func testSettingsPersistLanguageAndTheme() {
        let suiteName = "RetiliumTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.language, .system)
        XCTAssertEqual(settings.theme, .system)

        settings.language = .english
        settings.theme = .dark
        XCTAssertFalse(L10n.isChinese)

        let restored = AppSettings(defaults: defaults)
        XCTAssertEqual(restored.language, .english)
        XCTAssertEqual(restored.theme, .dark)
        XCTAssertFalse(L10n.isChinese)

        restored.language = .chinese
        XCTAssertTrue(L10n.isChinese)
        restored.theme = .light
        XCTAssertEqual(restored.theme, .light)

        // Leave the process in its default appearance/language for other tests.
        restored.theme = .system
        restored.language = .system
        L10n.apply(.chinese)
    }

    func testLanguageTitlesAndSystemResolution() {
        L10n.apply(.chinese)
        XCTAssertEqual(AppLanguage.chinese.title, "简体中文")
        XCTAssertEqual(AppLanguage.english.title, "English")
        XCTAssertEqual(AppLanguage.system.title, "跟随系统")
        XCTAssertEqual(AppTheme.system.title, "跟随系统")
        XCTAssertEqual(AppTheme.light.title, "浅色")
        XCTAssertEqual(AppTheme.dark.title, "深色")
        L10n.apply(.english)
        XCTAssertEqual(AppLanguage.system.title, "System")
        XCTAssertEqual(AppTheme.dark.title, "Dark")
        XCTAssertEqual(AppLanguage.chinese.resolvesToChinese, true)
        XCTAssertEqual(AppLanguage.english.resolvesToChinese, false)
    }

    func testAppInfoMetadataMatchesRepositoryVersionAndLicense() {
        XCTAssertEqual(AppInfo.repositoryURL.absoluteString, "https://github.com/whynbnb/Retilium")
        XCTAssertEqual(AppInfo.licenseURL.absoluteString, "https://github.com/whynbnb/Retilium/blob/main/LICENSE")
        XCTAssertEqual(AppInfo.repositoryDisplay, "github.com/whynbnb/Retilium")
        XCTAssertEqual(AppInfo.licenseName, "MIT License")
        XCTAssertEqual(AppInfo.copyright, "© 2026 0x574859")
        // Marketing version is displayed with two components (v1.0), not 1.0.0.
        let components = AppInfo.version.split(separator: ".")
        XCTAssertEqual(components.count, 2, "Unexpected version: \(AppInfo.version)")
        XCTAssertTrue(AppInfo.version.allSatisfy { $0.isNumber || $0 == "." })
        let infoVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        XCTAssertEqual(infoVersion, "1.0")
    }

    func testMenuBarSettingsPersistAndDefaultToVisible() {
        let suiteName = "RetiliumTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.showsMenuBarItem)
        XCTAssertEqual(settings.menuBarStyle, .compact)

        settings.showsMenuBarItem = false
        settings.menuBarStyle = .stacked
        XCTAssertFalse(defaults.bool(forKey: "settings.menuBar.show"))
        XCTAssertEqual(defaults.string(forKey: "settings.menuBar.style"), "stacked")

        let restored = AppSettings(defaults: defaults)
        XCTAssertFalse(restored.showsMenuBarItem)
        XCTAssertEqual(restored.menuBarStyle, .stacked)

        restored.showsMenuBarItem = true
        restored.menuBarStyle = .iconOnly
        let again = AppSettings(defaults: defaults)
        XCTAssertTrue(again.showsMenuBarItem)
        XCTAssertEqual(again.menuBarStyle, .iconOnly)
        XCTAssertEqual(Set(MenuBarStyle.allCases.map(\.rawValue)), ["compact", "stacked", "iconOnly"])

        L10n.apply(.chinese)
    }

    func testMenuBarRateComponentsFitFixedColumns() {
        func parts(_ bytesPerSecond: Double) -> [String] {
            let result = MenuBarLabelRenderer.rateComponents(bytesPerSecond)
            return [result.value, result.unit]
        }
        XCTAssertEqual(parts(0), ["0.00", "KB/s"])
        XCTAssertEqual(parts(-50), ["0.00", "KB/s"])
        XCTAssertEqual(parts(Double.nan), ["0.00", "KB/s"])
        XCTAssertEqual(parts(512), ["0.50", "KB/s"])
        XCTAssertEqual(parts(1024 * 4.73), ["4.73", "KB/s"])
        XCTAssertEqual(parts(1024 * 43.9), ["43.9", "KB/s"])
        XCTAssertEqual(parts(1024 * 171), ["171", "KB/s"])
        // 1023.6 KB/s rounds to "1024" but still fits the four-character number column.
        XCTAssertEqual(parts(1024 * 1023.6), ["1024", "KB/s"])
        XCTAssertEqual(parts(12.8 * 1_048_576), ["12.8", "MB/s"])
        XCTAssertEqual(parts(3.4 * 1_073_741_824), ["3.40", "GB/s"])
        XCTAssertEqual(parts(9_999 * 1_073_741_824), ["9999", "GB/s"])

        let samples: [Double] = [0, 12, 512, 1023, 1024, 5_300, 45_000, 130_000, 900_000, 1_500_000, 15_000_000, 250_000_000, 2_000_000_000, 80_000_000_000]
        for sample in samples {
            let result = MenuBarLabelRenderer.rateComponents(sample)
            XCTAssertGreaterThanOrEqual(result.value.count, 3, "Too short for fixed columns: \(result)")
            XCTAssertLessThanOrEqual(result.value.count, 4, "Too wide for fixed columns: \(result)")
            XCTAssertTrue(["KB/s", "MB/s", "GB/s"].contains(result.unit))
        }
    }

    func testMenuBarLabelRendererKeepsFixedWidthPerStyle() {
        let samples: [(Double, Double)] = [
            (0, 0),
            (47, 120),
            (999_000, 43_000),
            (12_800_000, 3_400_000_000)
        ]
        for style in MenuBarStyle.allCases {
            let reference = MenuBarLabelRenderer.image(download: samples[0].0, upload: samples[0].1, style: style)
            XCTAssertGreaterThan(reference.size.width, 0)
            XCTAssertGreaterThan(reference.size.height, 0)
            for sample in samples.dropFirst() {
                let image = MenuBarLabelRenderer.image(download: sample.0, upload: sample.1, style: style)
                XCTAssertEqual(image.size, reference.size, "Width must stay fixed for \(style) at \(sample)")
            }
        }

        // Relative footprints: compact is widest, stacked is narrow, icon-only is smallest.
        XCTAssertGreaterThan(MenuBarLabelRenderer.compactSize.width, MenuBarLabelRenderer.stackedSize.width)
        XCTAssertGreaterThan(MenuBarLabelRenderer.stackedSize.width, MenuBarLabelRenderer.iconSize.width)
        XCTAssertEqual(MenuBarLabelRenderer.stackedSize.height, 22)
        XCTAssertGreaterThan(MenuBarLabelRenderer.stackedSize.height, MenuBarLabelRenderer.compactSize.height)

        // Compact and stacked stay monochrome templates.
        XCTAssertTrue(MenuBarLabelRenderer.image(download: 5_000_000, upload: 1_000_000, style: .compact).isTemplate)
        XCTAssertTrue(MenuBarLabelRenderer.image(download: 5_000_000, upload: 1_000_000, style: .stacked).isTemplate)
        XCTAssertFalse(MenuBarLabelRenderer.usesColor(download: 5_000_000, upload: 1_000_000, style: .compact))
        XCTAssertFalse(MenuBarLabelRenderer.usesColor(download: 5_000_000, upload: 1_000_000, style: .stacked))

        // Icon only: template when idle, colored when either direction is active.
        XCTAssertTrue(MenuBarLabelRenderer.image(download: 0, upload: 0, style: .iconOnly).isTemplate)
        XCTAssertTrue(MenuBarLabelRenderer.image(download: 500, upload: 1023, style: .iconOnly).isTemplate)
        XCTAssertFalse(MenuBarLabelRenderer.usesColor(download: 500, upload: 1023, style: .iconOnly))

        XCTAssertEqual(MenuBarLabelRenderer.activityThreshold, 1024)
        XCTAssertTrue(MenuBarLabelRenderer.isActive(1024))
        XCTAssertFalse(MenuBarLabelRenderer.isActive(1023.9))
        XCTAssertFalse(MenuBarLabelRenderer.isActive(Double.nan))

        for sample in samples.dropFirst(2) {
            XCTAssertTrue(MenuBarLabelRenderer.usesColor(download: sample.0, upload: sample.1, style: .iconOnly))
        }
        let activeDownloadOnly = MenuBarLabelRenderer.image(download: 2_000_000, upload: 0, style: .iconOnly)
        XCTAssertFalse(activeDownloadOnly.isTemplate)
        XCTAssertTrue(MenuBarLabelRenderer.usesColor(download: 2_000_000, upload: 0, style: .iconOnly))
        let activeUploadOnly = MenuBarLabelRenderer.image(download: 0, upload: 2_000_000, style: .iconOnly)
        XCTAssertFalse(activeUploadOnly.isTemplate)
        XCTAssertTrue(MenuBarLabelRenderer.usesColor(download: 0, upload: 2_000_000, style: .iconOnly))
    }

    func testMenuBarImageCacheReusesRenderedImages() {
        // Same formatted values (different raw rates within the same display bucket) reuse the image.
        let first = MenuBarLabelRenderer.image(download: 5_000_000, upload: 1_000_000, style: .compact)
        let sameBucket = MenuBarLabelRenderer.image(download: 5_000_100, upload: 1_000_000, style: .compact)
        XCTAssertTrue(first === sameBucket)
        let different = MenuBarLabelRenderer.image(download: 9_000_000, upload: 1_000_000, style: .compact)
        XCTAssertFalse(first === different)

        let idleIcon = MenuBarLabelRenderer.image(download: 0, upload: 0, style: .iconOnly)
        let idleAgain = MenuBarLabelRenderer.image(download: 500, upload: 900, style: .iconOnly)
        XCTAssertTrue(idleIcon === idleAgain)
        XCTAssertTrue(idleIcon.isTemplate)

        let busyIcon = MenuBarLabelRenderer.image(download: 2_000_000, upload: 0, style: .iconOnly)
        let busyAgain = MenuBarLabelRenderer.image(download: 4_000_000, upload: 0, style: .iconOnly)
        XCTAssertTrue(busyIcon === busyAgain)
        XCTAssertFalse(busyIcon.isTemplate)
        XCTAssertFalse(idleIcon === busyIcon)
    }
}
