import XCTest
@testable import Retilium

final class PortEnhancementTests: XCTestCase {
    private func entry(port: Int, transport: LocalPortTransport = .tcp, pid: Int32, process: String, user: String = "tom", addresses: [String] = ["*"]) -> LocalPortEntry {
        LocalPortEntry(
            port: port, transport: transport, addresses: addresses, pid: pid, processName: process,
            user: user, executablePath: "/usr/bin/\(process)", bundleIdentifier: nil, isPrivilegedScan: false
        )
    }

    func testGroupingByProcess() {
        let entries = [
            entry(port: 8080, pid: 100, process: "node"),
            entry(port: 3000, pid: 100, process: "node"),
            entry(port: 5353, transport: .udp, pid: 100, process: "node"),
            entry(port: 8000, pid: 200, process: "python"),
            entry(port: 9000, pid: 300, process: "alpha"),
            entry(port: 9001, pid: 300, process: "alpha"),
            entry(port: 7000, pid: 400, process: "beta"),
            entry(port: 7001, pid: 400, process: "beta")
        ]
        let groups = LocalPortGrouping.group(entries)
        // Highest port-count process first, then alphabetical by process name with PID as tie-breaker.
        XCTAssertEqual(groups.map(\.pid), [100, 300, 400, 200])
        XCTAssertEqual(groups.map(\.processName), ["node", "alpha", "beta", "python"])
        XCTAssertEqual(groups.first?.entries.count, 3)
        XCTAssertEqual(groups.first?.tcpCount, 2)
        XCTAssertEqual(groups.first?.udpCount, 1)
        // Inside a group TCP comes before UDP and ports ascend.
        XCTAssertEqual(groups.first?.entries.map(\.port), [3000, 8080, 5353])
        XCTAssertEqual(groups.first?.entries.first?.transport, .tcp)
        XCTAssertTrue(LocalPortGrouping.group([]).isEmpty)
    }

    func testPortDiffDetectsAddedClosedAndPidChanges() {
        let node3000 = entry(port: 3000, pid: 100, process: "node")
        let dns = entry(port: 5353, transport: .udp, pid: 100, process: "node")
        let node8080 = entry(port: 8080, pid: 100, process: "node")
        let python8000 = entry(port: 8000, pid: 200, process: "python")

        let unchanged = LocalPortDiff.compare(previous: [node3000, dns], current: [node3000, dns])
        XCTAssertTrue(unchanged.isEmpty)

        let first = LocalPortDiff.compare(previous: [node3000, dns], current: [node3000, node8080, dns])
        XCTAssertEqual(first.added.map(\.id), [node8080.id])
        XCTAssertTrue(first.removed.isEmpty)
        XCTAssertFalse(first.isEmpty)

        // Closing two ports and adding another in the same refresh.
        let second = LocalPortDiff.compare(previous: [node3000, node8080, dns], current: [python8000])
        XCTAssertEqual(second.added.map(\.id), [python8000.id])
        XCTAssertEqual(second.removed.map(\.port), [3000, 5353, 8080])

        // The same port owned by a different PID is a different entry (old closed, new opened).
        let reopened = entry(port: 3000, pid: 999, process: "node")
        let swapped = LocalPortDiff.compare(previous: [node3000], current: [reopened])
        XCTAssertEqual(swapped.added.map(\.pid), [999])
        XCTAssertEqual(swapped.removed.map(\.pid), [100])

        // Results are ordered by port number.
        let ordered = LocalPortDiff.compare(previous: [], current: [node8080, node3000, python8000])
        XCTAssertEqual(ordered.added.map(\.port), [3000, 8000, 8080])
    }

    @MainActor
    func testViewModelExposesGroupedVisibleEntriesAndNewMarkers() {
        let model = LocalPortsViewModel()
        let web = entry(port: 8080, pid: 100, process: "node")
        let other = entry(port: 5000, transport: .udp, pid: 200, process: "ControlCenter")
        model.entries = [web, other]
        model.changes = PortChangeSummary(added: [web], removed: [])
        XCTAssertTrue(model.isNewEntry(web))
        XCTAssertFalse(model.isNewEntry(other))
        // Both groups have one port, so they sort alphabetically by process name: ControlCenter, node.
        XCTAssertEqual(model.groupedEntries.map(\.pid), [200, 100])

        // Grouping follows the search and transport filters.
        model.searchText = "node"
        XCTAssertEqual(model.groupedEntries.map(\.pid), [100])
        model.searchText = ""
        model.transportFilter = .udp
        XCTAssertEqual(model.groupedEntries.map(\.pid), [200])
        XCTAssertEqual(model.visibleEntries.map(\.port), [5000])
    }
}
