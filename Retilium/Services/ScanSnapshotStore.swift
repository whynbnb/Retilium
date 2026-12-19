import Foundation

/// A comparable device record stored inside a `ScanSnapshot`.
struct SnapshotDevice: Codable, Hashable, Sendable, Identifiable {
    let ip: String
    let name: String
    let macAddress: String?
    let vendor: String?
    let openPorts: [Int]
    let isGateway: Bool
    let isLocal: Bool

    /// Stable identity across snapshots: MAC address when known, otherwise the IP.
    var key: String {
        if let macAddress, !macAddress.isEmpty { return "mac:\(macAddress.uppercased())" }
        return "ip:\(ip)"
    }
    var id: String { key }
}

/// Point-in-time summary of a LAN scan saved for later comparison.
struct ScanSnapshot: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let interfaceName: String
    let subnet: String
    let devices: [SnapshotDevice]
}

struct SnapshotDeviceDelta: Equatable, Sendable, Identifiable {
    let before: SnapshotDevice
    let after: SnapshotDevice

    var id: String { after.key }
    var addedPorts: [Int] { after.openPorts.filter { !before.openPorts.contains($0) } }
    var removedPorts: [Int] { before.openPorts.filter { !after.openPorts.contains($0) } }
    var nameChanged: Bool { before.name != after.name }
    var ipChanged: Bool { before.ip != after.ip }
    var hasAnyChange: Bool {
        !addedPorts.isEmpty || !removedPorts.isEmpty || nameChanged || ipChanged || before.vendor != after.vendor
    }
}

struct SnapshotDiff: Equatable, Sendable {
    let added: [SnapshotDevice]
    let removed: [SnapshotDevice]
    let changed: [SnapshotDeviceDelta]
    let unchangedCount: Int

    var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }
}

enum ScanSnapshotStore {
    static let maxSnapshots = 20

    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Retilium", isDirectory: true)
            .appendingPathComponent("Snapshots", isDirectory: true)
    }

    static func makeSnapshot(
        devices: [DiscoveredDevice],
        interfaceName: String,
        interfaceTitle: String,
        subnet: String,
        createdAt: Date = Date()
    ) -> ScanSnapshot {
        let records = devices.map { device in
            SnapshotDevice(
                ip: device.ip,
                name: device.displayName,
                macAddress: device.macAddress,
                vendor: device.vendor,
                openPorts: device.sortedPorts.map(\.port),
                isGateway: device.isGateway,
                isLocal: device.isLocal
            )
        }.sorted { (IPv4.parse($0.ip) ?? 0) < (IPv4.parse($1.ip) ?? 0) }
        return ScanSnapshot(
            id: UUID(),
            createdAt: createdAt,
            interfaceName: interfaceName,
            subnet: subnet,
            devices: records
        )
    }

    static func makeSnapshot(
        devices: [DiscoveredDevice],
        interface: LANInterface,
        createdAt: Date = Date()
    ) -> ScanSnapshot {
        makeSnapshot(
            devices: devices,
            interfaceName: interface.name,
            interfaceTitle: interface.title,
            subnet: "\(interface.network.networkString)/\(interface.network.prefixLength)",
            createdAt: createdAt
        )
    }

    private static func fileURL(for id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent("snapshot-\(id.uuidString).json")
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Loads saved snapshots, newest first. Unreadable files are ignored.
    static func load(from directory: URL = defaultDirectory()) -> [ScanSnapshot] {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        let decoder = decoder()
        var snapshots: [ScanSnapshot] = []
        for url in urls where url.pathExtension.lowercased() == "json" && url.lastPathComponent.hasPrefix("snapshot-") {
            if let data = try? Data(contentsOf: url), let snapshot = try? decoder.decode(ScanSnapshot.self, from: data) {
                snapshots.append(snapshot)
            }
        }
        return snapshots.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }

    /// Saves a snapshot and prunes the oldest files so at most `maxSnapshots` are kept.
    static func save(_ snapshot: ScanSnapshot, to directory: URL = defaultDirectory(), maxSnapshots: Int = maxSnapshots) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encoder().encode(snapshot)
        try data.write(to: fileURL(for: snapshot.id, in: directory), options: .atomic)

        let all = load(from: directory)
        if all.count > max(1, maxSnapshots) {
            for stale in all.dropFirst(max(1, maxSnapshots)) {
                try? FileManager.default.removeItem(at: fileURL(for: stale.id, in: directory))
            }
        }
    }

    static func delete(id: UUID, from directory: URL = defaultDirectory()) {
        try? FileManager.default.removeItem(at: fileURL(for: id, in: directory))
    }
}

enum ScanSnapshotDiff {
    static func compare(before: ScanSnapshot, after: ScanSnapshot) -> SnapshotDiff {
        var beforeMap: [String: SnapshotDevice] = [:]
        for device in before.devices where beforeMap[device.key] == nil { beforeMap[device.key] = device }
        var afterMap: [String: SnapshotDevice] = [:]
        for device in after.devices where afterMap[device.key] == nil { afterMap[device.key] = device }

        let added = after.devices
            .filter { beforeMap[$0.key] == nil }
            .sorted { ipOrder($0, $1) }
        let removed = before.devices
            .filter { afterMap[$0.key] == nil }
            .sorted { ipOrder($0, $1) }
        var changed: [SnapshotDeviceDelta] = []
        var unchanged = 0
        for device in after.devices {
            guard let previous = beforeMap[device.key] else { continue }
            if previous == device {
                unchanged += 1
            } else {
                changed.append(SnapshotDeviceDelta(before: previous, after: device))
            }
        }
        changed.sort { ipOrder($0.after, $1.after) }
        return SnapshotDiff(added: added, removed: removed, changed: changed, unchangedCount: unchanged)
    }

    private static func ipOrder(_ lhs: SnapshotDevice, _ rhs: SnapshotDevice) -> Bool {
        let left = IPv4.parse(lhs.ip) ?? 0
        let right = IPv4.parse(rhs.ip) ?? 0
        if left != right { return left < right }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
