import XCTest
@testable import Retilium

final class WirelessAnalysisTests: XCTestCase {
    private func makeNetwork(
        ssid: String,
        rssi: Int,
        channel: Int?,
        band: String?,
        width: String? = "20 MHz",
        bssid: String = "AA:BB:CC:DD:EE:01"
    ) -> WiFiNetwork {
        WiFiNetwork(
            ssid: ssid, bssid: bssid, rssi: rssi, noise: -90,
            channelNumber: channel, band: band, channelWidth: width,
            phyMode: nil, security: "WPA2", isOpen: false, isConnected: false
        )
    }

    private func makeCurrent(channel: Int, band: String) -> WiFiCurrent {
        WiFiCurrent(
            isPowerOn: true, interfaceName: "en1", ssid: "Current", bssid: "AA:BB:CC:DD:EE:FF",
            rssi: -50, noise: -90, channelNumber: channel, band: band, channelWidth: "20 MHz",
            phyMode: nil, transmitRate: 866, security: "WPA2", countryCode: "CN", timestamp: Date()
        )
    }

    func testWidthParsing() {
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz("20 MHz"), 20)
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz("40 MHz"), 40)
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz("80 MHz"), 80)
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz("160 MHz"), 160)
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz(nil), 20)
        XCTAssertEqual(WiFiChannelAnalyzer.widthMHz("未知带宽"), 20)
        XCTAssertEqual(WiFiChannelAnalyzer.widthSlots("80 MHz"), 4)
        XCTAssertEqual(WiFiChannelAnalyzer.widthSlots("160 MHz"), 8)
        XCTAssertEqual(WiFiChannelAnalyzer.widthSlots(nil), 1)
        XCTAssertEqual(WiFiChannelAnalyzer.candidateChannels(for: "2.4 GHz"), [1, 6, 11])
        XCTAssertEqual(WiFiChannelAnalyzer.candidateChannels(for: "5 GHz").first, 36)
        XCTAssertEqual(WiFiChannelAnalyzer.candidateChannels(for: "6 GHz").last, 229)
    }

    func testChannelAnalysisGroupsAndRecommends24GHz() {
        let networks = [
            makeNetwork(ssid: "A", rssi: -40, channel: 1, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:01"),
            makeNetwork(ssid: "B", rssi: -46, channel: 1, band: "2.4 GHz", width: "40 MHz", bssid: "AA:BB:CC:DD:EE:02"),
            makeNetwork(ssid: "C", rssi: -70, channel: 6, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:03")
        ]
        let result = WiFiChannelAnalyzer.analyze(networks: networks, current: makeCurrent(channel: 1, band: "2.4 GHz"))
        XCTAssertEqual(result.bandGroups.map(\.band), ["2.4 GHz"])
        XCTAssertEqual(result.usages.map(\.channel), [1, 6])
        XCTAssertEqual(result.usages.first?.networkCount, 2)
        XCTAssertEqual(result.usages.first?.strongestRSSI, -40)
        XCTAssertEqual(result.usages.last?.networkCount, 1)

        let recommendation = result.recommendations.first { $0.band == "2.4 GHz" }
        XCTAssertEqual(recommendation?.channel, 11, "Channel 11 is the only non-overlapping channel without neighbours")
        XCTAssertEqual(recommendation?.interferingNetworks, 0)
        XCTAssertEqual(recommendation?.score, 0)
        XCTAssertEqual(recommendation?.isCurrent, false)

        // When the best channel is also the current one, it is marked as current. Channel 11 has
        // only one weak neighbour, while channels 1 and 6 carry strong networks.
        let quiet = WiFiChannelAnalyzer.analyze(
            networks: [
                makeNetwork(ssid: "N1", rssi: -40, channel: 1, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:01"),
                makeNetwork(ssid: "N2", rssi: -42, channel: 1, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:02"),
                makeNetwork(ssid: "N6", rssi: -40, channel: 6, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:03"),
                makeNetwork(ssid: "N11", rssi: -90, channel: 11, band: "2.4 GHz", bssid: "AA:BB:CC:DD:EE:04")
            ],
            current: makeCurrent(channel: 11, band: "2.4 GHz")
        )
        XCTAssertEqual(quiet.recommendations.first?.channel, 11)
        XCTAssertEqual(quiet.recommendations.first?.isCurrent, true)
        XCTAssertEqual(quiet.recommendations.first?.interferingNetworks, 1)
    }

    func testChannelAnalysis5GHzWideChannelOverlap() {
        let wide = makeNetwork(ssid: "Wide", rssi: -45, channel: 36, band: "5 GHz", width: "80 MHz")
        XCTAssertTrue(WiFiChannelAnalyzer.interferes(candidate: 36, network: wide, band: "5 GHz"))
        XCTAssertTrue(WiFiChannelAnalyzer.interferes(candidate: 40, network: wide, band: "5 GHz"))
        XCTAssertTrue(WiFiChannelAnalyzer.interferes(candidate: 48, network: wide, band: "5 GHz"))
        XCTAssertFalse(WiFiChannelAnalyzer.interferes(candidate: 52, network: wide, band: "5 GHz"))
        XCTAssertFalse(WiFiChannelAnalyzer.interferes(candidate: 149, network: wide, band: "5 GHz"))

        let result = WiFiChannelAnalyzer.analyze(networks: [wide], current: makeCurrent(channel: 36, band: "5 GHz"))
        XCTAssertEqual(result.usages.map(\.channel), [36])
        let recommendation = result.recommendations.first { $0.band == "5 GHz" }
        XCTAssertEqual(recommendation?.channel, 52, "Channels 36–48 are occupied by the 80 MHz block; 52 is the first free channel")
        XCTAssertEqual(recommendation?.interferingNetworks, 0)
        XCTAssertGreaterThan(result.recommendations.filter { $0.band == "5 GHz" }.count, 0)
    }

    func testChannelAnalysis6GHzAndNilChannels() {
        let wide6 = makeNetwork(ssid: "Six", rssi: -55, channel: 5, band: "6 GHz", width: "160 MHz")
        XCTAssertTrue(WiFiChannelAnalyzer.interferes(candidate: 33, network: wide6, band: "6 GHz"))
        XCTAssertFalse(WiFiChannelAnalyzer.interferes(candidate: 37, network: wide6, band: "6 GHz"))
        let hidden = makeNetwork(ssid: "Hidden", rssi: -30, channel: nil, band: nil)
        let result = WiFiChannelAnalyzer.analyze(networks: [wide6, hidden], current: nil)
        XCTAssertEqual(result.usages.map(\.channel), [5])
        XCTAssertEqual(result.recommendations.map(\.band), ["6 GHz"])
        XCTAssertEqual(result.recommendations.first?.channel, 37)

        let empty = WiFiChannelAnalyzer.analyze(networks: [], current: nil)
        XCTAssertTrue(empty.usages.isEmpty)
        XCTAssertTrue(empty.bandGroups.isEmpty)
        XCTAssertTrue(empty.recommendations.isEmpty)
    }

    func testRoamingEventSummary() {
        let event = RoamingEvent(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            fromSSID: "Home", fromBSSID: "AA:BB:CC:DD:EE:01", fromRSSI: -62,
            toSSID: "Home", toBSSID: "AA:BB:CC:DD:EE:02", toRSSI: -48
        )
        XCTAssertEqual(event.bssidSummary, "AA:BB:CC:DD:EE:01 → AA:BB:CC:DD:EE:02")
        let partial = RoamingEvent(date: Date(), fromSSID: nil, fromBSSID: nil, fromRSSI: nil, toSSID: nil, toBSSID: nil, toRSSI: nil)
        XCTAssertEqual(partial.bssidSummary, "— → —")
    }
}
