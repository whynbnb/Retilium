import Foundation

/// A process and all of its listening / bound ports, used by the grouped ports view.
struct LocalPortGroup: Identifiable, Equatable, Sendable {
    let pid: Int32
    let processName: String
    let user: String
    let entries: [LocalPortEntry]

    var id: Int32 { pid }
    var tcpCount: Int { entries.filter { $0.transport == .tcp }.count }
    var udpCount: Int { entries.filter { $0.transport == .udp }.count }

    static func == (lhs: LocalPortGroup, rhs: LocalPortGroup) -> Bool {
        lhs.pid == rhs.pid && lhs.entries == rhs.entries
    }
}

enum LocalPortGrouping {
    /// Groups entries by PID, keeping the highest port-count processes first and ports sorted
    /// by protocol then port number inside each group.
    static func group(_ entries: [LocalPortEntry]) -> [LocalPortGroup] {
        var byPID: [Int32: [LocalPortEntry]] = [:]
        for entry in entries {
            byPID[entry.pid, default: []].append(entry)
        }
        return byPID.map { pid, items in
            let sorted = items.sorted { lhs, rhs in
                if lhs.transport != rhs.transport { return lhs.transport == .tcp }
                if lhs.port != rhs.port { return lhs.port < rhs.port }
                return lhs.addresses.joined(separator: ",") < rhs.addresses.joined(separator: ",")
            }
            let first = sorted.first
            return LocalPortGroup(
                pid: pid,
                processName: first?.processName ?? "",
                user: first?.user ?? "",
                entries: sorted
            )
        }.sorted { lhs, rhs in
            if lhs.entries.count != rhs.entries.count { return lhs.entries.count > rhs.entries.count }
            let order = lhs.processName.localizedStandardCompare(rhs.processName)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.pid < rhs.pid
        }
    }
}

/// Difference between two scans of the same privilege scope.
struct PortChangeSummary: Equatable, Sendable {
    let added: [LocalPortEntry]
    let removed: [LocalPortEntry]

    var isEmpty: Bool { added.isEmpty && removed.isEmpty }
}

enum LocalPortDiff {
    /// Compares scans using `LocalPortEntry.id` (transport + port + PID) as identity. Newly opened
    /// listeners appear in `added`; listeners that disappeared appear in `removed`.
    static func compare(previous: [LocalPortEntry], current: [LocalPortEntry]) -> PortChangeSummary {
        let previousIDs = Set(previous.map(\.id))
        let currentIDs = Set(current.map(\.id))
        let added = current.filter { !previousIDs.contains($0.id) }.sorted(by: sortOrder)
        let removed = previous.filter { !currentIDs.contains($0.id) }.sorted(by: sortOrder)
        return PortChangeSummary(added: added, removed: removed)
    }

    private static func sortOrder(_ lhs: LocalPortEntry, _ rhs: LocalPortEntry) -> Bool {
        if lhs.port != rhs.port { return lhs.port < rhs.port }
        if lhs.transport != rhs.transport { return lhs.transport == .tcp }
        return lhs.pid < rhs.pid
    }
}
