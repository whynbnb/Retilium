import Foundation

struct DisplayInfo: Identifiable, Hashable, Sendable {
    let name: String
    let resolution: String
    let isMain: Bool
    let isOnline: Bool

    var id: String { "\(name)-\(resolution)" }
}

struct HardwareInfo: Sendable {
    var modelName: String
    var modelIdentifier: String
    var chip: String
    var totalCores: Int
    var performanceCores: Int
    var efficiencyCores: Int
    var gpuCores: Int?
    var memoryBytes: UInt64
    var storageTotalBytes: Int64
    var storageFreeBytes: Int64
    var bootROMVersion: String?
    var osLoaderVersion: String?
    var displays: [DisplayInfo]
    var architecture: String

    var storageUsedBytes: Int64 { max(0, storageTotalBytes - storageFreeBytes) }
    var storageUsedFraction: Double {
        guard storageTotalBytes > 0 else { return 0 }
        return min(max(Double(storageUsedBytes) / Double(storageTotalBytes), 0), 1)
    }
}

struct SoftwareInfo: Sendable {
    var osName: String
    var osVersion: String
    var osBuild: String
    var kernelVersion: String
    var uptime: TimeInterval
    var hostName: String
    var computerName: String
    var userName: String
    var shell: String
    var localeIdentifier: String
    var timeZoneIdentifier: String
    var architecture: String
    var appVersion: String

    var osDisplayName: String { "\(osName) \(osVersion)" }
}

struct SystemSnapshot: Sendable {
    var hardware: HardwareInfo
    var software: SoftwareInfo
    var network: NetworkSnapshot
    var loadedAt: Date
}

enum ByteFormatter {
    static func memory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1 {
            let rounded = gb.rounded()
            if abs(gb - rounded) < 0.05 { return "\(Int(rounded)) GB" }
            return String(format: "%.1f GB", gb)
        }
        return storage(Int64(bytes))
    }

    static func storage(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        formatter.allowedUnits = [.useGB, .useMB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }

    /// Compact binary throughput label such as `0 B/s`, `480 B/s`, `12.4 KB/s` or `1.25 MB/s`.
    static func rate(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond.isFinite ? bytesPerSecond : 0)
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var scaled = value
        var unitIndex = 0
        while scaled >= 1024, unitIndex < units.count - 1 {
            scaled /= 1024
            unitIndex += 1
        }
        if unitIndex == 0 { return "\(Int(scaled.rounded())) B/s" }
        if scaled >= 100 { return String(format: "%.0f %@", scaled, units[unitIndex]) }
        if scaled >= 10 { return String(format: "%.1f %@", scaled, units[unitIndex]) }
        return String(format: "%.2f %@", scaled, units[unitIndex])
    }
}

enum DurationFormatter {
    static func uptime(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(max(0, interval) / 60)
        let days = totalMinutes / 1440
        let hours = (totalMinutes % 1440) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return L("\(days) 天 \(hours) 小时 \(minutes) 分钟", "\(days)d \(hours)h \(minutes)m") }
        if hours > 0 { return L("\(hours) 小时 \(minutes) 分钟", "\(hours)h \(minutes)m") }
        return L("\(minutes) 分钟", "\(minutes)m")
    }

    static func short(_ interval: TimeInterval) -> String {
        if interval < 1 { return "\(Int(interval * 1000)) ms" }
        return String(format: "%.2f s", interval)
    }
}

enum TimestampFormatter {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func time(_ date: Date) -> String { formatter.string(from: date) }
    static func dateTime(_ date: Date) -> String { dateTimeFormatter.string(from: date) }

    static func relative(_ date: Date, now: Date = Date()) -> String {
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 1 { return L("刚刚", "Just now") }
        if delta < 60 { return L("\(Int(delta)) 秒前", "\(Int(delta))s ago") }
        if delta < 3600 { return L("\(Int(delta / 60)) 分钟前", "\(Int(delta / 60))m ago") }
        if delta < 86400 { return L("\(Int(delta / 3600)) 小时前", "\(Int(delta / 3600))h ago") }
        return L("\(Int(delta / 86400)) 天前", "\(Int(delta / 86400))d ago")
    }
}
