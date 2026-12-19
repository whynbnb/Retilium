import Foundation

/// One historical BSSID change observed while monitoring the current Wi-Fi connection.
struct RoamingEvent: Identifiable, Equatable, Sendable {
    let id = UUID()
    let date: Date
    let fromSSID: String?
    let fromBSSID: String?
    let fromRSSI: Int?
    let toSSID: String?
    let toBSSID: String?
    let toRSSI: Int?

    var bssidSummary: String {
        "\(fromBSSID ?? "—") → \(toBSSID ?? "—")"
    }
}

/// Occupancy summary for one channel on one band.
struct WiFiChannelUsage: Identifiable, Equatable, Sendable {
    let band: String
    let channel: Int
    let networkCount: Int
    let strongestRSSI: Int?

    var id: String { "\(band)-\(channel)" }
}

struct WiFiChannelBandUsage: Identifiable, Equatable, Sendable {
    let band: String
    let usages: [WiFiChannelUsage]
    var id: String { band }
}

struct WiFiChannelRecommendation: Identifiable, Equatable, Sendable {
    let band: String
    let channel: Int
    let score: Double
    let interferingNetworks: Int
    let isCurrent: Bool

    var id: String { "\(band)-\(channel)" }
}

struct WiFiChannelAnalysisResult: Equatable, Sendable {
    let usages: [WiFiChannelUsage]
    let bandGroups: [WiFiChannelBandUsage]
    let recommendations: [WiFiChannelRecommendation]
}

/// Estimates channel occupancy and recommends the least congested channel per band from a nearby
/// Wi-Fi scan. Uses frequency overlap for 2.4 GHz and standard channel-block widths for 5/6 GHz.
enum WiFiChannelAnalyzer {
    static let bandOrder = ["2.4 GHz", "5 GHz", "6 GHz"]
    static let twoPointFourCandidates = [1, 6, 11]
    static let fiveGHzChannels: [Int] = [
        36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128,
        132, 136, 140, 144, 149, 153, 157, 161, 165
    ]
    static let sixGHzChannels: [Int] = Array(stride(from: 5, through: 229, by: 4))

    static func widthMHz(_ label: String?) -> Int {
        guard let label else { return 20 }
        let digits = label.prefix(while: { $0.isNumber })
        return max(20, Int(digits) ?? 20)
    }

    static func widthSlots(_ label: String?) -> Int {
        max(1, widthMHz(label) / 20)
    }

    static func candidateChannels(for band: String) -> [Int] {
        if band.hasPrefix("2.4") { return twoPointFourCandidates }
        if band.hasPrefix("6") { return sixGHzChannels }
        if band.hasPrefix("5") { return fiveGHzChannels }
        return []
    }

    /// Whether a network occupies spectrum that overlaps a 20 MHz channel at `candidate`.
    static func interferes(candidate: Int, network: WiFiNetwork, band: String) -> Bool {
        guard let networkChannel = network.channelNumber else { return false }
        if band.hasPrefix("2.4") {
            guard let candidateFreq = WiFiChannelInfo.frequencyMHz(channel: candidate, band: band),
                  let networkFreq = WiFiChannelInfo.frequencyMHz(channel: networkChannel, band: band) else {
                return false
            }
            let threshold = Double(widthMHz(network.channelWidth) + 20) / 2.0
            return abs(Double(candidateFreq - networkFreq)) < threshold
        }
        let channels = band.hasPrefix("6") ? sixGHzChannels : fiveGHzChannels
        guard let candidateIndex = channels.firstIndex(of: candidate),
              let networkIndex = channels.firstIndex(of: networkChannel) else { return false }
        let slots = widthSlots(network.channelWidth)
        let blockStart = networkIndex - (networkIndex % slots)
        let blockEnd = blockStart + slots - 1
        return candidateIndex >= blockStart && candidateIndex <= blockEnd
    }

    static func analyze(networks: [WiFiNetwork], current: WiFiCurrent?) -> WiFiChannelAnalysisResult {
        // 1. Occupied channels grouped by band and channel number.
        var usageMap: [String: [Int: (count: Int, strongest: Int)]] = [:]
        for network in networks {
            guard let channel = network.channelNumber else { continue }
            let band = network.bandGroup
            var entry = usageMap[band]?[channel] ?? (0, Int.min)
            entry.count += 1
            entry.strongest = max(entry.strongest, network.rssi)
            usageMap[band, default: [:]][channel] = entry
        }
        let orderedBands = bandOrder.filter { usageMap[$0] != nil }
            + usageMap.keys.filter { !bandOrder.contains($0) }.sorted()
        var usages: [WiFiChannelUsage] = []
        var groups: [WiFiChannelBandUsage] = []
        for band in orderedBands {
            let entries = (usageMap[band] ?? [:]).map { channel, value in
                WiFiChannelUsage(band: band, channel: channel, networkCount: value.count, strongestRSSI: value.strongest == Int.min ? nil : value.strongest)
            }.sorted { $0.channel < $1.channel }
            usages.append(contentsOf: entries)
            groups.append(WiFiChannelBandUsage(band: band, usages: entries))
        }

        // 2. Score standard candidate channels for every band that has scan data.
        var recommendations: [WiFiChannelRecommendation] = []
        for band in orderedBands where !band.hasPrefix("未知") {
            let bandNetworks = networks.filter { $0.bandGroup == band && $0.channelNumber != nil }
            guard !bandNetworks.isEmpty else { continue }
            let candidates = candidateChannels(for: band)
            guard !candidates.isEmpty else { continue }
            let currentChannel = current?.band == band ? current?.channelNumber : nil
            var scored: [WiFiChannelRecommendation] = []
            for candidate in candidates {
                var score = 0.0
                var interfering = 0
                for network in bandNetworks where interferes(candidate: candidate, network: network, band: band) {
                    let strength = max(0.1, min(1.0, Double(network.rssi + 95) / 60.0))
                    let sameChannel = network.channelNumber == candidate
                    score += strength * (sameChannel ? 1.0 : 0.4)
                    interfering += 1
                }
                scored.append(WiFiChannelRecommendation(
                    band: band,
                    channel: candidate,
                    score: score,
                    interferingNetworks: interfering,
                    isCurrent: candidate == currentChannel
                ))
            }
            if let best = scored.sorted(by: { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.0001 { return lhs.score < rhs.score }
                if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
                return lhs.channel < rhs.channel
            }).first {
                recommendations.append(best)
            }
        }
        return WiFiChannelAnalysisResult(usages: usages, bandGroups: groups, recommendations: recommendations)
    }
}
