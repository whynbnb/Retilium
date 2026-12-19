import Foundation
import UserNotifications

/// Intervals offered by LAN watch mode.
enum AutoScanInterval: Int, CaseIterable, Identifiable, Sendable {
    case thirtySeconds = 30
    case oneMinute = 60
    case fiveMinutes = 300

    var id: Int { rawValue }
    var seconds: TimeInterval { TimeInterval(rawValue) }

    var title: String {
        switch self {
        case .thirtySeconds: L("每 30 秒", "Every 30 s")
        case .oneMinute: L("每 1 分钟", "Every minute")
        case .fiveMinutes: L("每 5 分钟", "Every 5 minutes")
        }
    }

    var shortTitle: String {
        switch self {
        case .thirtySeconds: L("30 秒", "30 s")
        case .oneMinute: L("1 分钟", "1 min")
        case .fiveMinutes: L("5 分钟", "5 min")
        }
    }
}

/// Human-readable summary of what changed between two scans, used for local notifications.
struct LANChangeSummary: Sendable, Equatable {
    struct PortChange: Sendable, Equatable {
        let device: String
        let ports: [Int]
    }

    let appeared: [String]
    let portChanges: [PortChange]

    var isEmpty: Bool { appeared.isEmpty && portChanges.isEmpty }

    var title: String {
        L("局域网发生变化", "LAN Changes Detected")
    }

    var body: String {
        var parts: [String] = []
        if !appeared.isEmpty {
            let names = appeared.prefix(4).joined(separator: L("、", ", "))
            let suffix = appeared.count > 4 ? L(" 等 \(appeared.count) 台", " +\(appeared.count - 4) more") : ""
            parts.append(L("新出现：\(names)\(suffix)", "Appeared: \(names)\(suffix)"))
        }
        for change in portChanges.prefix(3) {
            let ports = change.ports.prefix(6).map(String.init).joined(separator: ", ")
            let suffix = change.ports.count > 6 ? "…" : ""
            parts.append(L("\(change.device) 新开端口 \(ports)\(suffix)", "\(change.device) opened \(ports)\(suffix)"))
        }
        return parts.joined(separator: L("；", "; "))
    }

    /// Diffs a scan against the immediately previous scan. An empty `previousKeys` means there is
    /// no baseline yet, so nothing is reported. Local Mac entries are ignored.
    static func compare(
        previousKeys: Set<String>,
        devices: [DiscoveredDevice],
        addedPorts: [String: [Int]]
    ) -> LANChangeSummary {
        guard !previousKeys.isEmpty else {
            return LANChangeSummary(appeared: [], portChanges: [])
        }
        var appeared: [String] = []
        var appearedKeys = Set<String>()
        for device in devices where !device.isLocal {
            let key = device.aliasKey
            guard !previousKeys.contains(key) else { continue }
            appeared.append(device.displayName)
            appearedKeys.insert(key)
        }
        var portChanges: [PortChange] = []
        for (key, ports) in addedPorts {
            guard previousKeys.contains(key), !appearedKeys.contains(key), !ports.isEmpty else { continue }
            guard let device = devices.first(where: { $0.aliasKey == key }), !device.isLocal else { continue }
            portChanges.append(PortChange(device: device.displayName, ports: ports.sorted()))
        }
        portChanges.sort { $0.device.localizedStandardCompare($1.device) == .orderedAscending }
        appeared.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        return LANChangeSummary(appeared: appeared, portChanges: portChanges)
    }
}

/// Thin wrapper around `UNUserNotificationCenter`: permission is requested lazily when the user
/// enables watch mode, and notifications are only delivered if the system reports authorization.
enum LANChangeNotifier {
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return false
        }
    }

    static func notify(_ summary: LANChangeSummary) async {
        guard !summary.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = summary.title
        content.body = summary.body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "lan-change-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
