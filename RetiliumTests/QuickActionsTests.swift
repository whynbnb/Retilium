import XCTest
@testable import Retilium

final class QuickActionsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.apply(.chinese)
    }

    override func tearDown() {
        L10n.apply(.chinese)
        super.tearDown()
    }

    func testStatusDialogTextLocalized() {
        var summary = QuickNetworkSummary()
        summary.localIP = "192.168.31.83"
        summary.interfaceName = "以太网"
        summary.gateway = "192.168.31.1"
        summary.wifiConnected = true
        summary.wifiSSID = "CMCC-260-104"
        summary.wifiRSSI = -45
        let zh = summary.statusDialogText
        XCTAssertTrue(zh.contains("本机 IP 192.168.31.83（以太网）"))
        XCTAssertTrue(zh.contains("网关 192.168.31.1"))
        XCTAssertTrue(zh.contains("Wi-Fi CMCC-260-104 · -45 dBm"))

        L10n.apply(.english)
        let en = summary.statusDialogText
        XCTAssertTrue(en.contains("Local IP 192.168.31.83 (以太网)"))
        XCTAssertTrue(en.contains("gateway 192.168.31.1"))
        XCTAssertTrue(en.contains("Wi-Fi CMCC-260-104 · -45 dBm"))

        // Connected without a visible SSID (Location not granted).
        var hiddenName = QuickNetworkSummary()
        hiddenName.localIP = "10.0.0.5"
        hiddenName.wifiConnected = true
        hiddenName.wifiRSSI = -60
        XCTAssertTrue(hiddenName.statusDialogText.contains("Wi-Fi connected"))
        XCTAssertFalse(hiddenName.statusDialogText.contains("dBm"))

        var disconnected = QuickNetworkSummary()
        disconnected.wifiConnected = false
        XCTAssertEqual(disconnected.statusDialogText, "Wi-Fi not connected.")
    }

    func testScanDialogText() {
        var summary = QuickNetworkSummary()
        summary.subnet = "192.168.31.0/24"
        summary.deviceCount = 3
        summary.localDeviceCount = 2
        summary.openPortCount = 5
        summary.deviceNames = ["router", "nas", "printer"]
        let zh = summary.scanDialogText
        XCTAssertTrue(zh.contains("在 192.168.31.0/24 发现 3 台设备"))
        XCTAssertTrue(zh.contains("另有本机 2 个地址"))
        XCTAssertTrue(zh.contains("开放端口 5 个"))
        XCTAssertTrue(zh.contains("设备：router、nas、printer。"))

        L10n.apply(.english)
        let en = summary.scanDialogText
        XCTAssertTrue(en.contains("LAN scan complete: 3 devices on 192.168.31.0/24"))
        XCTAssertTrue(en.contains("(+2 local addresses)"))
        XCTAssertTrue(en.contains("5 open ports"))
        XCTAssertTrue(en.contains("Devices: router, nas, printer."))

        // Only the first five names are listed; extra devices are summarised with "…".
        var many = QuickNetworkSummary()
        many.subnet = "192.168.31.0/24"
        many.deviceCount = 7
        many.deviceNames = ["a", "b", "c", "d", "e"]
        XCTAssertTrue(many.scanDialogText.contains("Devices: a, b, c, d, e …"))

        // No devices / ports and no local addresses.
        var quiet = QuickNetworkSummary()
        quiet.subnet = "10.0.0.0/24"
        quiet.deviceCount = 0
        quiet.localDeviceCount = 0
        quiet.openPortCount = 0
        XCTAssertEqual(quiet.scanDialogText, "LAN scan complete: 0 devices on 10.0.0.0/24, 0 open ports.")
    }

    func testErrorSummaryIsReturnedVerbatim() {
        var summary = QuickNetworkSummary()
        summary.error = "No scannable LAN interface."
        XCTAssertEqual(summary.statusDialogText, "No scannable LAN interface.")
        XCTAssertEqual(summary.scanDialogText, "No scannable LAN interface.")
    }

    func testLiveNetworkStatusSummary() async {
        let summary = await QuickActionsService.networkStatus()
        let ip = summary.localIP
        XCTAssertNotNil(ip, "The test host should have an active IPv4 interface")
        if let ip {
            XCTAssertTrue(summary.statusDialogText.contains(ip))
        }
        XCTAssertNil(summary.deviceCount, "A status-only summary must not claim scan results")
    }
}
