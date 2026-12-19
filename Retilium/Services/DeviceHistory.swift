import Foundation

/// Persistent record of a device seen by LAN scans. Kept in `UserDefaults` as JSON so the app can
/// recognise new devices, returning devices, newly opened ports and devices that went offline.
struct KnownDeviceRecord: Codable, Sendable, Equatable, Identifiable {
    var key: String
    var name: String
    var lastIP: String
    var macAddress: String?
    var vendor: String?
    var firstSeen: Date
    var lastSeen: Date
    var seenCount: Int
    var openPorts: [Int]
    var subnet: String?

    var id: String { key }
}

/// Result of merging one finished scan into the known-device history.
struct DeviceHistoryUpdate: Sendable, Equatable {
    var records: [String: KnownDeviceRecord]
    /// Devices never seen before this scan.
    var newKeys: Set<String>
    /// Devices seen in an earlier scan but absent from the immediately previous scan.
    var returningKeys: Set<String>
    /// Open ports that were not open the last time the device was seen.
    var addedPorts: [String: [Int]]
    /// Known devices on the same subnet that were not present in this scan.
    var offline: [KnownDeviceRecord]
    /// Keys of the devices present in this scan (fed back as `previousScanKeys` next time).
    var currentKeys: Set<String>
}

enum DeviceHistory {
    static let defaultMaxRecords = 500

    /// Diffs a scan against the stored history and returns the updated history plus change sets.
    /// Passing an empty `previousScanKeys` (first scan after launch or after Clear Results) never
    /// marks devices as returning, but still reports genuinely unseen and newly opened ports.
    static func update(
        history: [String: KnownDeviceRecord],
        devices: [DiscoveredDevice],
        previousScanKeys: Set<String>,
        subnet: String?,
        now: Date = Date(),
        maxRecords: Int = defaultMaxRecords
    ) -> DeviceHistoryUpdate {
        var records = history
        var newKeys = Set<String>()
        var returningKeys = Set<String>()
        var addedPorts: [String: [Int]] = [:]
        var currentKeys = Set<String>()
        let sortedDevices = devices.sorted { (IPv4.parse($0.ip) ?? 0) < (IPv4.parse($1.ip) ?? 0) }

        for device in sortedDevices {
            let key = device.aliasKey
            currentKeys.insert(key)
            let ports = device.sortedPorts.map(\.port)
            let existing = history[key]

            if existing == nil {
                newKeys.insert(key)
            } else if !previousScanKeys.isEmpty, !previousScanKeys.contains(key) {
                returningKeys.insert(key)
            }

            if let existing {
                let added = ports.filter { !existing.openPorts.contains($0) }
                if !added.isEmpty { addedPorts[key] = added }
            }

            records[key] = KnownDeviceRecord(
                key: key,
                name: device.displayName,
                lastIP: device.ip,
                macAddress: device.macAddress,
                vendor: device.vendor,
                firstSeen: existing?.firstSeen ?? now,
                lastSeen: now,
                seenCount: (existing?.seenCount ?? 0) + 1,
                openPorts: ports,
                subnet: subnet ?? existing?.subnet
            )
        }

        let offline = records.values.filter { record in
            guard let subnet, record.subnet == subnet else { return false }
            return !currentKeys.contains(record.key)
        }.sorted { lhs, rhs in
            if lhs.lastSeen != rhs.lastSeen { return lhs.lastSeen > rhs.lastSeen }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        if records.count > maxRecords {
            let keep = records.values.sorted { $0.lastSeen > $1.lastSeen }.prefix(maxRecords)
            records = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0) })
        }

        return DeviceHistoryUpdate(
            records: records,
            newKeys: newKeys,
            returningKeys: returningKeys,
            addedPorts: addedPorts,
            offline: offline,
            currentKeys: currentKeys
        )
    }

    static func forgetting(_ key: String, in history: [String: KnownDeviceRecord]) -> [String: KnownDeviceRecord] {
        var copy = history
        copy.removeValue(forKey: key)
        return copy
    }
}

/// Persists known-device history in `UserDefaults` under `settings.lan.history`.
enum DeviceHistoryStore {
    static let storageKey = "settings.lan.history"

    static func load(from defaults: UserDefaults = .standard) -> [String: KnownDeviceRecord] {
        guard let data = defaults.data(forKey: storageKey) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: KnownDeviceRecord].self, from: data)) ?? [:]
    }

    static func save(_ records: [String: KnownDeviceRecord], to defaults: UserDefaults = .standard) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }
}
