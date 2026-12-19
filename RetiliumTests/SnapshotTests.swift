import XCTest
@testable import Retilium

final class SnapshotTests: XCTestCase {
    private func makeDevice(
        ip: String,
        mac: String?,
        name: String,
        ports: [Int],
        vendor: String = "Vendor",
        gateway: Bool = false,
        local: Bool = false
    ) -> DiscoveredDevice {
        DiscoveredDevice(
            ip: ip, macAddress: mac, vendor: vendor, hostname: name, bonjourName: nil,
            openPorts: ports.map { OpenPort(port: $0, service: "", latencyMS: nil) },
            bonjourServices: [], latencyMS: nil, discoveryMethods: [],
            lastSeen: Date(timeIntervalSince1970: 1_700_000_000), isGateway: gateway, isLocal: local
        )
    }

    private func makeSnapshot(devices: [DiscoveredDevice], at date: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> ScanSnapshot {
        ScanSnapshotStore.makeSnapshot(
            devices: devices, interfaceName: "en0", interfaceTitle: "Ethernet",
            subnet: "192.168.50.0/24", createdAt: date
        )
    }

    private func makeInterface() -> LANInterface {
        LANInterface(
            name: "en0", displayName: "Ethernet",
            network: IPv4Network(address: IPv4.parse("192.168.50.10")!, netmask: IPv4.mask(forPrefix: 24), prefixLength: 24),
            macAddress: "AA:BB:CC:DD:EE:00", index: 1, isPrimary: true, gateway: "192.168.50.1"
        )
    }

    func testSnapshotKeysAndPayload() {
        let withMAC = SnapshotDevice(ip: "192.168.50.1", name: "router", macAddress: "aa:bb:cc:dd:ee:01", vendor: "Acme", openPorts: [80], isGateway: true, isLocal: false)
        XCTAssertEqual(withMAC.key, "mac:AA:BB:CC:DD:EE:01")
        let withoutMAC = SnapshotDevice(ip: "192.168.50.2", name: "printer", macAddress: nil, vendor: nil, openPorts: [], isGateway: false, isLocal: false)
        XCTAssertEqual(withoutMAC.key, "ip:192.168.50.2")

        // Snapshot devices are sorted by IP regardless of the input order.
        let devices = [
            makeDevice(ip: "192.168.50.30", mac: "CC:00:00:00:00:03", name: "Printer", ports: [9100]),
            makeDevice(ip: "192.168.50.1", mac: "AA:00:00:00:00:01", name: "Router", ports: [80, 443], gateway: true),
            makeDevice(ip: "192.168.50.10", mac: nil, name: "Laptop", ports: [])
        ]
        let snapshot = makeSnapshot(devices: devices)
        XCTAssertEqual(snapshot.devices.map(\.ip), ["192.168.50.1", "192.168.50.10", "192.168.50.30"])
        XCTAssertEqual(snapshot.subnet, "192.168.50.0/24")
        XCTAssertEqual(snapshot.interfaceName, "en0")
        XCTAssertEqual(snapshot.devices.first?.openPorts, [80, 443])
        XCTAssertEqual(snapshot.devices.first?.isGateway, true)
        XCTAssertEqual(snapshot.devices[1].key, "ip:192.168.50.10")
    }

    func testSnapshotDiff() {
        let routerBefore = makeDevice(ip: "192.168.50.1", mac: "AA:00:00:00:00:01", name: "Router", ports: [80], gateway: true)
        let nas = makeDevice(ip: "192.168.50.10", mac: "BB:00:00:00:00:02", name: "NAS", ports: [22, 445])
        let phoneBefore = makeDevice(ip: "192.168.50.20", mac: nil, name: "Phone", ports: [])
        let routerAfter = makeDevice(ip: "192.168.50.1", mac: "AA:00:00:00:00:01", name: "Router", ports: [80, 443], gateway: true)
        let phoneAfter = makeDevice(ip: "192.168.50.20", mac: nil, name: "New Phone", ports: [])
        let printer = makeDevice(ip: "192.168.50.30", mac: "CC:00:00:00:00:03", name: "Printer", ports: [9100])

        let before = makeSnapshot(devices: [routerBefore, nas, phoneBefore], at: Date(timeIntervalSince1970: 1_700_000_000))
        let after = makeSnapshot(devices: [routerAfter, phoneAfter, printer], at: Date(timeIntervalSince1970: 1_700_000_100))
        let diff = ScanSnapshotDiff.compare(before: before, after: after)
        XCTAssertFalse(diff.isEmpty)
        XCTAssertEqual(diff.added.map(\.ip), ["192.168.50.30"])
        XCTAssertEqual(diff.removed.map(\.ip), ["192.168.50.10"])
        XCTAssertEqual(diff.changed.map(\.after.ip), ["192.168.50.1", "192.168.50.20"])
        XCTAssertEqual(diff.unchangedCount, 0)

        let routerDelta = diff.changed[0]
        XCTAssertEqual(routerDelta.addedPorts, [443])
        XCTAssertTrue(routerDelta.removedPorts.isEmpty)
        XCTAssertFalse(routerDelta.nameChanged)
        XCTAssertFalse(routerDelta.ipChanged)

        let phoneDelta = diff.changed[1]
        XCTAssertTrue(phoneDelta.nameChanged)
        XCTAssertEqual(phoneDelta.before.name, "Phone")
        XCTAssertEqual(phoneDelta.after.name, "New Phone")
        XCTAssertTrue(phoneDelta.addedPorts.isEmpty)
        XCTAssertTrue(phoneDelta.removedPorts.isEmpty)

        // Comparing a snapshot with itself reports no differences.
        let identical = ScanSnapshotDiff.compare(before: after, after: after)
        XCTAssertTrue(identical.isEmpty)
        XCTAssertEqual(identical.unchangedCount, 3)

        // A MAC that moves to another IP is a changed device, not a remove + add.
        let boxBefore = makeDevice(ip: "192.168.50.40", mac: "DD:00:00:00:00:04", name: "Box", ports: [22])
        let boxAfter = makeDevice(ip: "192.168.50.41", mac: "DD:00:00:00:00:04", name: "Box", ports: [22, 8080])
        let moved = ScanSnapshotDiff.compare(before: makeSnapshot(devices: [boxBefore]), after: makeSnapshot(devices: [boxAfter]))
        XCTAssertTrue(moved.added.isEmpty)
        XCTAssertTrue(moved.removed.isEmpty)
        XCTAssertEqual(moved.changed.count, 1)
        XCTAssertTrue(moved.changed[0].ipChanged)
        XCTAssertEqual(moved.changed[0].addedPorts, [8080])
        XCTAssertEqual(moved.changed[0].before.ip, "192.168.50.40")
        XCTAssertEqual(moved.changed[0].after.ip, "192.168.50.41")

        // Removed ports are reported as well.
        let closed = ScanSnapshotDiff.compare(before: after, after: before)
        let routerClosed = closed.changed.first { $0.after.ip == "192.168.50.1" }
        XCTAssertEqual(routerClosed?.removedPorts, [443])
        XCTAssertTrue(routerClosed?.addedPorts.isEmpty ?? false)
    }

    func testSnapshotStoreRoundTripPruneDeleteAndCorruptFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RetiliumSnapshotTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertTrue(ScanSnapshotStore.load(from: directory).isEmpty, "A missing directory yields no snapshots")

        let device = makeDevice(ip: "192.168.50.10", mac: "BB:00:00:00:00:02", name: "NAS", ports: [22])
        let s0 = makeSnapshot(devices: [device], at: Date(timeIntervalSince1970: 1_700_000_000))
        let s1 = makeSnapshot(devices: [device], at: Date(timeIntervalSince1970: 1_700_000_100))
        let s2 = makeSnapshot(devices: [device], at: Date(timeIntervalSince1970: 1_700_000_200))
        try ScanSnapshotStore.save(s0, to: directory, maxSnapshots: 2)
        try ScanSnapshotStore.save(s1, to: directory, maxSnapshots: 2)
        try ScanSnapshotStore.save(s2, to: directory, maxSnapshots: 2)

        // Only the two newest snapshots remain, newest first, with full payload fidelity.
        let loaded = ScanSnapshotStore.load(from: directory)
        XCTAssertEqual(loaded.map(\.id), [s2.id, s1.id])
        XCTAssertEqual(loaded.first?.devices.first?.name, "NAS")
        XCTAssertEqual(loaded.first?.devices.first?.openPorts, [22])
        XCTAssertEqual(loaded.first?.createdAt, s2.createdAt)

        // Corrupt files are ignored.
        try Data("not json".utf8).write(to: directory.appendingPathComponent("snapshot-corrupt.json"))
        XCTAssertEqual(ScanSnapshotStore.load(from: directory).count, 2)

        ScanSnapshotStore.delete(id: s2.id, from: directory)
        XCTAssertEqual(ScanSnapshotStore.load(from: directory).map(\.id), [s1.id])

        // Deleting a non-existent snapshot is harmless.
        ScanSnapshotStore.delete(id: UUID(), from: directory)
        XCTAssertEqual(ScanSnapshotStore.load(from: directory).map(\.id), [s1.id])
    }

    @MainActor
    func testViewModelSavesLoadsAndDeletesSnapshots() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RetiliumSnapshotVMTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = LANScannerViewModel(snapshotDirectory: directory)
        XCTAssertTrue(model.snapshots.isEmpty)

        // Saving without a scan explains why nothing was saved.
        model.saveCurrentSnapshot()
        XCTAssertTrue(model.snapshots.isEmpty)
        XCTAssertNotNil(model.actionNotice)

        let remote = makeDevice(ip: "192.168.50.1", mac: "AA:00:00:00:00:01", name: "Router", ports: [80], gateway: true)
        let scan = LANScanResult(
            devices: [remote], duration: 1, totalHosts: 254, arpDeviceCount: 1, bonjourRecordCount: 0,
            scannedAt: Date(), interface: makeInterface()
        )
        model.lastScan = scan
        model.devices = scan.devices

        model.saveCurrentSnapshot()
        XCTAssertEqual(model.snapshots.count, 1)
        XCTAssertEqual(model.snapshots.first?.devices.map(\.name), ["Router"])
        XCTAssertEqual(model.snapshots.first?.subnet, "192.168.50.0/24")
        XCTAssertEqual(model.snapshots.first?.interfaceName, "en0")
        XCTAssertNotNil(model.actionNotice)

        model.saveCurrentSnapshot()
        XCTAssertEqual(model.snapshots.count, 2)

        // A new view model loads the persisted snapshots from the same directory.
        let reloaded = LANScannerViewModel(snapshotDirectory: directory)
        XCTAssertEqual(reloaded.snapshots.count, 2)
        let newestID = reloaded.snapshots[0].id
        model.deleteSnapshot(newestID)
        XCTAssertEqual(model.snapshots.count, 1)
        XCTAssertFalse(model.snapshots.contains { $0.id == newestID })
        XCTAssertEqual(LANScannerViewModel(snapshotDirectory: directory).snapshots.count, 1)
    }
}
