import XCTest
import Foundation
import Darwin
@testable import Retilium

final class ServiceFingerprintTests: XCTestCase {
    // MARK: Parsers

    func testFingerprintHTTPParser() {
        let response = "HTTP/1.1 200 OK\r\nServer: nginx/1.25\r\nContent-Type: text/html\r\n\r\n<html><head><title>Hello &amp; World</title></head></html>"
        let banner = FingerprintParser.parseHTTP(Data(response.utf8))
        XCTAssertEqual(banner?.statusLine, "HTTP/1.1 200 OK")
        XCTAssertEqual(banner?.server, "nginx/1.25")
        XCTAssertEqual(banner?.title, "Hello & World")

        let multiline = "HTTP/1.0 401 Unauthorized\r\nWWW-Authenticate: Basic\r\n\r\n<HTML><TITLE>\n  Router &quot;Admin&quot;\n</TITLE></HTML>"
        let second = FingerprintParser.parseHTTP(Data(multiline.utf8))
        XCTAssertEqual(second?.statusLine, "HTTP/1.0 401 Unauthorized")
        XCTAssertNil(second?.server)
        XCTAssertEqual(second?.title, "Router \"Admin\"")

        let headerOnly = "HTTP/1.1 204 No Content\r\nServer: \r\n\r\n"
        let third = FingerprintParser.parseHTTP(Data(headerOnly.utf8))
        XCTAssertEqual(third?.statusLine, "HTTP/1.1 204 No Content")
        XCTAssertNil(third?.server)
        XCTAssertNil(third?.title)

        XCTAssertNil(FingerprintParser.parseHTTP(Data()))
        XCTAssertNil(FingerprintParser.parseHTTP(Data("SSH-2.0-OpenSSH_9.6\r\n".utf8)))
        XCTAssertNil(FingerprintParser.parseHTTP(Data([0x16, 0x03, 0x01, 0x00, 0xFF])))
    }

    func testFingerprintRTSPParser() {
        let response = "RTSP/1.0 200 OK\r\nCSeq: 1\r\nServer: CameraFW/2.1\r\nPublic: OPTIONS, DESCRIBE, SETUP\r\n\r\n"
        let banner = FingerprintParser.parseRTSP(Data(response.utf8))
        XCTAssertEqual(banner?.statusLine, "RTSP/1.0 200 OK")
        XCTAssertEqual(banner?.server, "CameraFW/2.1")
        XCTAssertNil(banner?.title)
        XCTAssertNil(FingerprintParser.parseRTSP(Data("HTTP/1.1 200 OK\r\n\r\n".utf8)))
        XCTAssertNil(FingerprintParser.parseRTSP(Data()))
    }

    func testFingerprintBannerParser() {
        XCTAssertEqual(FingerprintParser.parseBanner(Data("SSH-2.0-OpenSSH_9.6\r\n".utf8)), "SSH-2.0-OpenSSH_9.6")
        XCTAssertEqual(FingerprintParser.parseBanner(Data("RFB 003.008\n".utf8)), "RFB 003.008")
        XCTAssertEqual(FingerprintParser.parseBanner(Data("220 (vsFTPd 3.0.5)\r\n".utf8)), "220 (vsFTPd 3.0.5)")
        XCTAssertNil(FingerprintParser.parseBanner(Data()))
        XCTAssertNil(FingerprintParser.parseBanner(Data("ab".utf8)), "Too short to be a meaningful banner")
        XCTAssertNil(FingerprintParser.parseBanner(Data([0x00, 0x01, 0x02, 0x03, 0x04, 0x05])), "Binary handshakes are ignored")
        XCTAssertNil(FingerprintParser.parseBanner(Data([0xFF, 0xFB, 0x01, 0xFF, 0xFD, 0x03]))) // Telnet negotiation
    }

    func testServiceFingerprintSummaryAndExpiry() {
        let ssh = ServiceFingerprint(port: 22, banner: "SSH-2.0-OpenSSH_9.6")
        XCTAssertFalse(ssh.isTLS)
        XCTAssertTrue(ssh.hasContent)
        XCTAssertEqual(ssh.summary, "SSH-2.0-OpenSSH_9.6")
        XCTAssertNil(ssh.daysUntilExpiry())

        let empty = ServiceFingerprint(port: 1234)
        XCTAssertFalse(empty.hasContent)
        XCTAssertEqual(empty.summary, "")

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let notAfter = now.addingTimeInterval(10 * 86_400)
        let web = ServiceFingerprint(
            port: 443,
            banner: "HTTP/1.1 200 OK",
            server: "nginx",
            title: "Router",
            tlsSubject: "router.local",
            tlsIssuer: "Router CA",
            tlsNotAfter: notAfter
        )
        XCTAssertTrue(web.isTLS)
        XCTAssertEqual(web.summary, "HTTP/1.1 200 OK · Server: nginx · Router")
        XCTAssertEqual(web.daysUntilExpiry(now: now), 10)
        XCTAssertEqual(web.daysUntilExpiry(now: now.addingTimeInterval(11 * 86_400)), -1)

        // A Server value duplicated inside the banner is not repeated in the summary.
        let duplicateServer = ServiceFingerprint(port: 80, banner: "HTTP/1.1 200 OK nginx", server: "nginx")
        XCTAssertEqual(duplicateServer.summary, "HTTP/1.1 200 OK nginx")

        let certOnly = ServiceFingerprint(port: 8443, tlsSubject: "device.local")
        XCTAssertEqual(certOnly.summary, "TLS")
    }

    // MARK: Live probes

    private final class LocalTestServer: @unchecked Sendable {
        let port: UInt16
        private let fd: Int32
        private let response: Data
        private let waitForRequest: Bool
        private let queue = DispatchQueue(label: "me.whynbnb.retilium.tests.server")

        init?(response: String, waitForRequest: Bool) {
            self.response = Data(response.utf8)
            self.waitForRequest = waitForRequest
            let socketFD = socket(AF_INET, SOCK_STREAM, 0)
            guard socketFD >= 0 else { return nil }
            var reuse: Int32 = 1
            _ = setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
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
            guard bindResult == 0, listen(socketFD, 2) == 0 else {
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
            queue.async { [self] in
                let client = accept(fd, nil, nil)
                guard client >= 0 else { return }
                defer { Darwin.close(client) }
                if waitForRequest {
                    var buffer = [UInt8](repeating: 0, count: 2048)
                    _ = recv(client, &buffer, buffer.count, 0)
                }
                _ = self.response.withUnsafeBytes { rawBuffer in
                    send(client, rawBuffer.baseAddress, self.response.count, 0)
                }
                usleep(15_000)
            }
        }

        func stop() {
            Darwin.close(fd)
        }
    }

    func testLiveHTTPFingerprintProbe() async throws {
        let response = "HTTP/1.1 200 OK\r\nServer: RetiliumTest/1.0\r\nContent-Type: text/html\r\n\r\n<html><head><title>Retilium &amp; Test</title></head></html>"
        let server = try XCTUnwrap(LocalTestServer(response: response, waitForRequest: true))
        defer { server.stop() }

        let fingerprint = await ServiceFingerprintService.probe(
            ip: "127.0.0.1", port: Int(server.port), timeout: 1.2, modeOverride: .http
        )
        let found = try XCTUnwrap(fingerprint)
        XCTAssertEqual(found.port, Int(server.port))
        XCTAssertEqual(found.banner, "HTTP/1.1 200 OK")
        XCTAssertEqual(found.server, "RetiliumTest/1.0")
        XCTAssertEqual(found.title, "Retilium & Test")
        XCTAssertFalse(found.isTLS)
    }

    func testLiveRTSPFingerprintProbe() async throws {
        let response = "RTSP/1.0 401 Unauthorized\r\nCSeq: 1\r\nServer: RetiliumCam/1.0\r\n\r\n"
        let server = try XCTUnwrap(LocalTestServer(response: response, waitForRequest: true))
        defer { server.stop() }

        let fingerprint = await ServiceFingerprintService.probe(
            ip: "127.0.0.1", port: Int(server.port), timeout: 1.2, modeOverride: .rtsp
        )
        XCTAssertEqual(fingerprint?.banner, "RTSP/1.0 401 Unauthorized")
        XCTAssertEqual(fingerprint?.server, "RetiliumCam/1.0")
    }

    func testLivePassiveBannerProbe() async throws {
        let server = try XCTUnwrap(LocalTestServer(response: "SSH-2.0-RetiliumTest\r\n", waitForRequest: false))
        defer { server.stop() }

        let fingerprint = await ServiceFingerprintService.probe(
            ip: "127.0.0.1", port: Int(server.port), timeout: 1.2, modeOverride: .passive
        )
        XCTAssertEqual(fingerprint?.banner, "SSH-2.0-RetiliumTest")
        XCTAssertNil(fingerprint?.server)
        XCTAssertNil(fingerprint?.title)
    }

    func testFingerprintScanSkipsNonTextPortsAndInvalidIP() async {
        let skippedOnly = await ServiceFingerprintService.scan(ip: "127.0.0.1", ports: [445, 53, 137, 9100])
        XCTAssertTrue(skippedOnly.isEmpty)
        let invalid = await ServiceFingerprintService.scan(ip: "not-an-ip", ports: [80])
        XCTAssertTrue(invalid.isEmpty)
        let invalidProbe = await ServiceFingerprintService.probe(ip: "not-an-ip", port: 80)
        XCTAssertNil(invalidProbe)
    }
}
