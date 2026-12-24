import Foundation
import Darwin
import Observation

/// Byte counters for one network interface, read from the BSD `AF_LINK` records.
struct InterfaceByteCounters: Equatable, Sendable {
    var received: UInt64
    var sent: UInt64
}

/// One sample of aggregate non-loopback interface throughput.
struct ThroughputSample: Identifiable, Equatable, Sendable {
    let date: Date
    let downloadBytesPerSecond: Double
    let uploadBytesPerSecond: Double

    var id: Date { date }
}

/// Reads interface byte counters via `getifaddrs` and converts deltas into per-second rates.
/// No privileges, helpers or external services are required.
enum NetworkThroughput {
    /// BSD interface counters are 32-bit and wrap; used to recover the delta across a wrap.
    static let counterModulus: UInt64 = 1 << 32

    /// Computes the increase between two counter readings. A counter that moved backwards either
    /// wrapped (small forward distance) or was reset with the interface (large distance → 0).
    static func counterDelta(previous: UInt64, current: UInt64) -> UInt64 {
        if current >= previous { return current - previous }
        let wrapped = counterModulus - previous + current
        return wrapped <= counterModulus / 2 ? wrapped : 0
    }

    /// Aggregate throughput across interfaces present in both snapshots.
    static func rates(
        previous: [String: InterfaceByteCounters],
        current: [String: InterfaceByteCounters],
        elapsed: TimeInterval
    ) -> (download: Double, upload: Double) {
        guard elapsed > 0 else { return (0, 0) }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (name, now) in current {
            guard let before = previous[name] else { continue }
            received &+= counterDelta(previous: before.received, current: now.received)
            sent &+= counterDelta(previous: before.sent, current: now.sent)
        }
        return (Double(received) / elapsed, Double(sent) / elapsed)
    }

    /// Sums `AF_LINK` counters over active, non-loopback interfaces (one record per interface).
    static func readCounters() -> [String: InterfaceByteCounters] {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return [:] }
        defer { freeifaddrs(addresses) }

        var result: [String: InterfaceByteCounters] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }
            let flags = Int32(interface.pointee.ifa_flags)
            guard let address = interface.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK) else { continue }
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: interface.pointee.ifa_name)
            guard result[name] == nil, let data = interface.pointee.ifa_data else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            result[name] = InterfaceByteCounters(
                received: UInt64(stats.ifi_ibytes),
                sent: UInt64(stats.ifi_obytes)
            )
        }
        return result
    }

    /// Live aggregate counters for the current process (exposed for diagnostics and tests).
    static func readAggregateCounters() -> InterfaceByteCounters {
        var total = InterfaceByteCounters(received: 0, sent: 0)
        for counters in readCounters().values {
            total.received &+= counters.received
            total.sent &+= counters.sent
        }
        return total
    }
}

/// Samples interface throughput once per second while the Overview page is visible and keeps a
/// short rolling history for the hero sparkline.
@MainActor
@Observable
final class NetworkThroughputMonitor {
    var downloadBytesPerSecond: Double = 0
    var uploadBytesPerSecond: Double = 0
    var history: [ThroughputSample] = []
    var hasSample = false

    @ObservationIgnored private var lastCounters: [String: InterfaceByteCounters]?
    @ObservationIgnored private var lastSampleAt: Date?
    @ObservationIgnored private let maxSamples: Int
    /// After a pause longer than this (e.g. page was hidden), the next reading becomes the new
    /// baseline instead of producing an averaged burst.
    private let maxGap: TimeInterval = 5

    init(maxSamples: Int = 40) {
        self.maxSamples = max(2, maxSamples)
    }

    func sample(at now: Date = Date()) async {
        let counters = await Task.detached(priority: .utility) {
            NetworkThroughput.readCounters()
        }.value
        record(counters: counters, at: now)
    }

    /// Applies a counter snapshot. Exposed for tests so rate/history behaviour can be checked
    /// without touching real interfaces.
    func record(counters: [String: InterfaceByteCounters], at now: Date) {
        defer {
            lastCounters = counters
            lastSampleAt = now
        }
        guard let previous = lastCounters, let lastDate = lastSampleAt else { return }
        let elapsed = now.timeIntervalSince(lastDate)
        guard elapsed >= 0.2, elapsed <= maxGap else { return }
        let rates = NetworkThroughput.rates(previous: previous, current: counters, elapsed: elapsed)
        // Publish only real changes so idle sampling does not re-render every observer each second.
        if downloadBytesPerSecond != rates.download { downloadBytesPerSecond = rates.download }
        if uploadBytesPerSecond != rates.upload { uploadBytesPerSecond = rates.upload }
        if !hasSample { hasSample = true }
        history.append(ThroughputSample(date: now, downloadBytesPerSecond: rates.download, uploadBytesPerSecond: rates.upload))
        if history.count > maxSamples {
            history.removeFirst(history.count - maxSamples)
        }
    }

    func reset() {
        downloadBytesPerSecond = 0
        uploadBytesPerSecond = 0
        history = []
        hasSample = false
        lastCounters = nil
        lastSampleAt = nil
    }
}
