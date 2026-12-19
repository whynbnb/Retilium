import Foundation
import Observation

enum PortTransportFilter: String, CaseIterable, Identifiable {
    case all
    case tcp
    case udp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: L("全部", "All")
        case .tcp: "TCP"
        case .udp: "UDP"
        }
    }
}

@MainActor
@Observable
final class LocalPortsViewModel {
    var entries: [LocalPortEntry] = []
    var isScanning = false
    var errorMessage: String?
    var lastUpdated: Date?
    var includeSystemProcesses = false
    var isPrivileged = false
    var hasScanned = false

    var searchText = ""
    var transportFilter: PortTransportFilter = .all
    var selectedEntryID: String?
    /// Difference from the previous scan in the same privilege scope, when there is one.
    var changes: PortChangeSummary?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    var visibleEntries: [LocalPortEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            switch transportFilter {
            case .all: break
            case .tcp: if entry.transport != .tcp { return false }
            case .udp: if entry.transport != .udp { return false }
            }
            guard !query.isEmpty else { return true }
            if String(entry.port).contains(query) { return true }
            if entry.processName.lowercased().contains(query) { return true }
            if String(entry.pid).contains(query) { return true }
            if entry.user.lowercased().contains(query) { return true }
            if entry.service.lowercased().contains(query) { return true }
            if entry.addresses.contains(where: { $0.lowercased().contains(query) }) { return true }
            if (entry.executablePath ?? "").lowercased().contains(query) { return true }
            return false
        }
    }

    var selectedEntry: LocalPortEntry? {
        guard let selectedEntryID else { return nil }
        return entries.first { $0.id == selectedEntryID }
    }

    /// Visible entries grouped by owning process, for the grouped presentation.
    var groupedEntries: [LocalPortGroup] { LocalPortGrouping.group(visibleEntries) }

    func isNewEntry(_ entry: LocalPortEntry) -> Bool {
        changes?.added.contains(where: { $0.id == entry.id }) ?? false
    }

    var tcpCount: Int { entries.filter { $0.transport == .tcp }.count }
    var udpCount: Int { entries.filter { $0.transport == .udp }.count }
    var processCount: Int { Set(entries.map(\.pid)).count }
    var systemProcessCount: Int { entries.filter { $0.pid < 500 || $0.user == "root" || $0.user.hasPrefix("_") }.count }

    /// Used by the dashboard so the first launch already shows local port statistics.
    func loadIfNeeded() async {
        guard !hasScanned, !isScanning else { return }
        await refresh()
    }

    func refresh(includeSystem: Bool? = nil) async {
        let useAdmin = includeSystem ?? includeSystemProcesses
        generation += 1
        let currentGeneration = generation
        scanTask?.cancel()
        isScanning = true
        errorMessage = nil
        let previousEntries = entries
        let previousPrivileged = isPrivileged
        let hadBaseline = hasScanned && !previousEntries.isEmpty
        let task = Task { [weak self] in
            do {
                let result = try await LocalPortService.scan(includeSystemProcesses: useAdmin)
                guard let self, self.generation == currentGeneration else { return }
                self.entries = result.entries
                self.lastUpdated = result.scannedAt
                self.isPrivileged = result.isPrivileged
                self.includeSystemProcesses = useAdmin
                self.hasScanned = true
                self.isScanning = false
                self.errorMessage = nil
                // Only diff scans with the same privilege scope; switching scopes changes every row.
                if hadBaseline, previousPrivileged == result.isPrivileged {
                    let diff = LocalPortDiff.compare(previous: previousEntries, current: result.entries)
                    self.changes = diff.isEmpty ? nil : diff
                } else {
                    self.changes = nil
                }
                if let selectedEntryID = self.selectedEntryID,
                   !result.entries.contains(where: { $0.id == selectedEntryID }) {
                    self.selectedEntryID = nil
                }
            } catch {
                guard let self, self.generation == currentGeneration else { return }
                self.isScanning = false
                self.includeSystemProcesses = false
                if case LocalPortError.cancelled = error {
                    self.errorMessage = L("已取消管理员授权，仍显示当前用户可见的端口。", "Administrator authorization was cancelled. Showing ports visible to the current user.")
                } else {
                    self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
                self.hasScanned = true
            }
        }
        scanTask = task
        await task.value
    }

    func setScope(includeSystem: Bool) {
        if includeSystem == includeSystemProcesses, hasScanned, !isScanning { return }
        if includeSystem, isPrivileged { return }
        Task { await refresh(includeSystem: includeSystem) }
    }

    func selectEntry(_ id: String?) {
        guard id != selectedEntryID else { return }
        selectedEntryID = id
    }

    func cancel() {
        generation += 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        includeSystemProcesses = isPrivileged
        errorMessage = L("已取消扫描。", "Scan cancelled.")
    }
}
