import XCTest
import Darwin
@testable import Retilium

final class NetworkToolsTests: XCTestCase {
    // MARK: Host validation

    func testSanitizeHostAndServer() {
        XCTAssertEqual(NetworkToolsService.sanitizeHost("  example.com  "), "example.com")
        XCTAssertEqual(NetworkToolsService.sanitizeHost("192.168.31.1"), "192.168.31.1")
        XCTAssertEqual(NetworkToolsService.sanitizeHost("fe80::1%en0"), "fe80::1%en0")
        XCTAssertNil(NetworkToolsService.sanitizeHost(""))
        XCTAssertNil(NetworkToolsService.sanitizeHost("   "))
        XCTAssertNil(NetworkToolsService.sanitizeHost("-c"))
        XCTAssertNil(NetworkToolsService.sanitizeHost("@1.1.1.1"))
        XCTAssertNil(NetworkToolsService.sanitizeHost("example.com; rm -rf /"))
        XCTAssertNil(NetworkToolsService.sanitizeHost("two words"))
        XCTAssertNil(NetworkToolsService.sanitizeHost("-"))

        XCTAssertEqual(NetworkToolsService.sanitizeServer("1.1.1.1"), "1.1.1.1")
        XCTAssertEqual(NetworkToolsService.sanitizeServer(" dns.google "), "dns.google")
        XCTAssertEqual(NetworkToolsService.sanitizeServer("2606:4700:4700::1111"), "2606:4700:4700::1111")
        XCTAssertNil(NetworkToolsService.sanitizeServer(""))
        XCTAssertNil(NetworkToolsService.sanitizeServer("@1.1.1.1"))
        XCTAssertNil(NetworkToolsService.sanitizeServer("-p"))
        XCTAssertNil(NetworkToolsService.sanitizeServer("http://1.1.1.1"))
    }

    // MARK: Ping parsing

    func testPingOutputParsing() {
        let success = """
        PING 192.168.31.1 (192.168.31.1): 56 data bytes
        64 bytes from 192.168.31.1: icmp_seq=0 ttl=64 time=1.234 ms

        --- 192.168.31.1 ping statistics ---
        4 packets transmitted, 4 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 0.912/1.234/1.567/0.234 ms
        """
        let stats = PingOutput.parse(success)
        XCTAssertEqual(stats?.transmitted, 4)
        XCTAssertEqual(stats?.received, 4)
        XCTAssertEqual(stats?.packetLossPercent, 0.0)
        XCTAssertEqual(stats?.minMS, 0.912)
        XCTAssertEqual(stats?.avgMS, 1.234)
        XCTAssertEqual(stats?.maxMS, 1.567)
        XCTAssertEqual(stats?.stddevMS, 0.234)

        // Duplicates are tolerated and partial loss without replies has no round-trip line.
        let partial = """
        --- 10.0.0.1 ping statistics ---
        4 packets transmitted, 3 packets received, +1 duplicates, 25.0% packet loss
        """
        let partialStats = PingOutput.parse(partial)
        XCTAssertEqual(partialStats?.received, 3)
        XCTAssertEqual(partialStats?.packetLossPercent, 25.0)
        XCTAssertNil(partialStats?.avgMS)

        let totalLoss = """
        --- 10.0.0.2 ping statistics ---
        4 packets transmitted, 0 packets received, 100.0% packet loss
        """
        let lossStats = PingOutput.parse(totalLoss)
        XCTAssertEqual(lossStats?.received, 0)
        XCTAssertEqual(lossStats?.packetLossPercent, 100.0)
        XCTAssertNil(lossStats?.minMS)

        XCTAssertNil(PingOutput.parse(""))
        XCTAssertNil(PingOutput.parse("ping: cannot resolve nope: Unknown host"))
    }

    func testToolArguments() {
        XCTAssertEqual(
            PingOutput.arguments(host: "192.168.31.1", count: 4),
            ["-c", "4", "-W", "1000", "-t", "8", "192.168.31.1"]
        )
        XCTAssertEqual(PingOutput.arguments(host: "example.com", count: 99)[1], "20")
        XCTAssertEqual(PingOutput.arguments(host: "example.com", count: 0)[1], "1")

        XCTAssertEqual(
            TracerouteOutput.arguments(host: "example.com", maxHops: 16),
            ["-n", "-m", "16", "-q", "1", "-w", "1", "example.com"]
        )
        XCTAssertEqual(TracerouteOutput.arguments(host: "example.com", maxHops: 99)[2], "30")
    }

    // MARK: DNS

    func testDNSQueryArgumentsAndAnswerParsing() {
        XCTAssertEqual(
            DNSQuery.arguments(host: "example.com", type: .a, server: ""),
            ["+short", "+time=3", "+tries=1", "+nocmd", "+nostats", "example.com", "A"]
        )
        let withServer = DNSQuery.arguments(host: "example.com", type: .mx, server: " 1.1.1.1 ")
        XCTAssertEqual(withServer?.last, "MX")
        XCTAssertTrue(withServer?.contains("@1.1.1.1") ?? false)
        XCTAssertTrue(withServer?.contains("example.com") ?? false)

        let reverse = DNSQuery.arguments(host: "8.8.8.8", type: .ptr, server: "1.1.1.1")
        XCTAssertEqual(reverse?.suffix(2), ["-x", "8.8.8.8"])
        XCTAssertTrue(reverse?.contains("@1.1.1.1") ?? false)

        // PTR against a hostname falls back to a normal PTR query.
        let ptrName = DNSQuery.arguments(host: "example.com", type: .ptr, server: "")
        XCTAssertEqual(ptrName?.suffix(2), ["example.com", "PTR"])

        XCTAssertNil(DNSQuery.arguments(host: "", type: .a, server: ""))
        XCTAssertNil(DNSQuery.arguments(host: "-x", type: .a, server: ""))
        XCTAssertNil(DNSQuery.arguments(host: "example.com", type: .a, server: "bad server"))

        let output = """
        ; comment line
        1.1.1.1
        1.0.0.1

          1.1.1.1 \n
        """
        XCTAssertEqual(DNSQuery.parseAnswers(output), ["1.1.1.1", "1.0.0.1"])
        XCTAssertTrue(DNSQuery.parseAnswers("").isEmpty)
    }

    // MARK: Subnet calculator

    func testSubnetCalculatorParsing() {
        let slash24 = SubnetCalculator.parse("192.168.31.83/24")
        XCTAssertEqual(slash24?.prefixLength, 24)
        XCTAssertEqual(slash24?.netmask, "255.255.255.0")
        XCTAssertEqual(slash24?.wildcard, "0.0.0.255")
        XCTAssertEqual(slash24?.network, "192.168.31.0")
        XCTAssertEqual(slash24?.broadcast, "192.168.31.255")
        XCTAssertEqual(slash24?.firstHost, "192.168.31.1")
        XCTAssertEqual(slash24?.lastHost, "192.168.31.254")
        XCTAssertEqual(slash24?.totalAddresses, 256)
        XCTAssertEqual(slash24?.usableHosts, 254)
        XCTAssertEqual(slash24?.cidr, "192.168.31.0/24")
        XCTAssertEqual(slash24?.usableRange, "192.168.31.1 – 192.168.31.254")
        XCTAssertFalse(slash24?.scope.isEmpty ?? true)

        // Dotted netmask input and tolerated whitespace around the slash.
        let masked = SubnetCalculator.parse(" 10.0.5.7 / 255.255.0.0 ")
        XCTAssertEqual(masked?.prefixLength, 16)
        XCTAssertEqual(masked?.network, "10.0.0.0")
        XCTAssertEqual(masked?.broadcast, "10.0.255.255")
        XCTAssertEqual(masked?.usableHosts, 65534)
        XCTAssertEqual(masked?.cidr, "10.0.0.0/16")

        // Prefix 0 covers the whole IPv4 space.
        let all = SubnetCalculator.parse("0.0.0.0/0")
        XCTAssertEqual(all?.totalAddresses, 4_294_967_296)
        XCTAssertEqual(all?.usableHosts, 4_294_967_294)
        XCTAssertEqual(all?.firstHost, "0.0.0.1")
        XCTAssertEqual(all?.lastHost, "255.255.255.254")

        // RFC 3021 /31 and single-host /32.
        let pointToPoint = SubnetCalculator.parse("203.0.113.4/31")
        XCTAssertEqual(pointToPoint?.usableHosts, 2)
        XCTAssertEqual(pointToPoint?.firstHost, "203.0.113.4")
        XCTAssertEqual(pointToPoint?.lastHost, "203.0.113.5")
        XCTAssertEqual(pointToPoint?.totalAddresses, 2)

        let single = SubnetCalculator.parse("203.0.113.9/32")
        XCTAssertEqual(single?.usableHosts, 1)
        XCTAssertEqual(single?.firstHost, "203.0.113.9")
        XCTAssertEqual(single?.lastHost, "203.0.113.9")
        XCTAssertEqual(single?.netmask, "255.255.255.255")
        XCTAssertEqual(single?.wildcard, "0.0.0.0")
    }

    func testSubnetCalculatorRejectsInvalidInput() {
        XCTAssertNil(SubnetCalculator.parse(""))
        XCTAssertNil(SubnetCalculator.parse("   "))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/33"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/-1"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/abc"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/255.0.255.0"), "Non-contiguous netmask must be rejected")
        XCTAssertNil(SubnetCalculator.parse("999.1.1.1/24"))
        XCTAssertNil(SubnetCalculator.parse("192.168.1.1/24/24"))
    }

    // MARK: Live TCP probe

    private final class LocalListener {
        let fd: Int32
        let port: UInt16

        init?() {
            let socketFD = socket(AF_INET, SOCK_STREAM, 0)
            guard socketFD >= 0 else { return nil }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = 0
            address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            let bindResult = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    Darwin.bind(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bindResult == 0, listen(socketFD, 4) == 0 else {
                Darwin.close(socketFD)
                return nil
            }
            var bound = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let nameResult = withUnsafeMutablePointer(to: &bound) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    getsockname(socketFD, sockaddrPointer, &length)
                }
            }
            guard nameResult == 0 else {
                Darwin.close(socketFD)
                return nil
            }
            fd = socketFD
            port = UInt16(bigEndian: bound.sin_port)
        }

        func close() {
            Darwin.close(fd)
        }
    }

    func testLiveTCPPortProbe() async throws {
        let listener = try XCTUnwrap(LocalListener(), "Unable to bind a loopback listener")
        defer { listener.close() }

        let open = await TCPPortProbe.check(host: "127.0.0.1", port: Int(listener.port), timeout: 2)
        guard case .reachable(let latency) = open else {
            return XCTFail("Expected the local listener to be reachable, got \(open)")
        }
        XCTAssertGreaterThanOrEqual(latency, 0)
        XCTAssertLessThan(latency, 2000)

        // Port 1 on loopback is not listening and should fail quickly.
        let started = Date()
        let closed = await TCPPortProbe.check(host: "127.0.0.1", port: 1, timeout: 2)
        XCTAssertEqual(closed, .unreachable)
        XCTAssertLessThan(Date().timeIntervalSince(started), 3)

        // Port 0 is never valid.
        let invalid = await TCPPortProbe.check(host: "127.0.0.1", port: 0, timeout: 1)
        XCTAssertEqual(invalid, .unreachable)
    }

    // MARK: View model validation

    @MainActor
    func testToolsViewModelValidatesInputsWithoutLaunching() {
        let model = NetworkToolsViewModel()
        model.pingHost = "bad host"
        model.runPing()
        XCTAssertNotNil(model.pingError)
        XCTAssertFalse(model.pingIsRunning)

        model.traceHost = "-n"
        model.runTraceroute()
        XCTAssertNotNil(model.traceError)

        model.dnsName = "example.com"
        model.dnsServer = "bad server"
        model.runDNSLookup()
        XCTAssertNotNil(model.dnsError)

        model.probeHost = "example.com"
        model.probePort = "70000"
        model.runPortProbe()
        XCTAssertNotNil(model.probeError)
        XCTAssertNil(model.probeStatus)

        model.subnetInput = "10.0.0.5/30"
        XCTAssertEqual(model.subnetResult?.usableHosts, 2)
        model.subnetInput = "not a subnet"
        XCTAssertNil(model.subnetResult)
    }
}
