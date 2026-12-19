import XCTest
@testable import Retilium

final class BluetoothEnhancementTests: XCTestCase {
    private func makeDevice(
        id: UUID = UUID(),
        name: String? = "Tracker",
        rssi: Int = -60,
        connectable: Bool = true,
        manufacturerID: Int? = 0x004C,
        services: [String] = ["180F", "180D"],
        customName: String? = nil
    ) -> BLEDevice {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var device = BLEDevice(
            id: id, name: name, rssi: rssi, txPower: nil, manufacturerID: manufacturerID,
            manufacturerDataHex: "", serviceUUIDs: services, isConnectable: connectable,
            firstSeen: now, lastSeen: now, advertisementCount: 1
        )
        device.customName = customName
        return device
    }

    func testBLEDeviceCustomNameOverridesBroadcastName() {
        let named = makeDevice(name: "Broadcast", customName: "My Tracker")
        XCTAssertEqual(named.displayName, "My Tracker")
        XCTAssertFalse(named.isUnnamed)

        // A custom name also makes an unnamed device eligible for the "Hide Unnamed" filter.
        let unnamed = makeDevice(name: nil, customName: "  Office Beacon  ")
        XCTAssertEqual(unnamed.displayName, "  Office Beacon  ")
        XCTAssertFalse(unnamed.isUnnamed)

        let blankCustom = makeDevice(name: nil, customName: "   ")
        XCTAssertEqual(blankCustom.displayName, L("未命名设备", "Unnamed Device"))
        XCTAssertTrue(blankCustom.isUnnamed)

        let broadcast = makeDevice(name: "Speaker", customName: nil)
        XCTAssertEqual(broadcast.displayName, "Speaker")
    }

    func testBLEDeviceFilter() {
        let apple = makeDevice(name: "Apple Device", connectable: true, manufacturerID: 0x004C, services: ["180F"])
        let unnamed = makeDevice(name: nil, connectable: false, manufacturerID: 0x0059, services: ["180D"])
        let unknownVendor = makeDevice(name: "Mystery", connectable: true, manufacturerID: nil, services: [])

        var filter = BLEDeviceFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertTrue([apple, unnamed, unknownVendor].allSatisfy { filter.matches($0) })

        filter.hideUnnamed = true
        XCTAssertTrue(filter.isActive)
        XCTAssertTrue(filter.matches(apple))
        XCTAssertFalse(filter.matches(unnamed))

        filter = BLEDeviceFilter(onlyConnectable: true)
        XCTAssertTrue(filter.matches(apple))
        XCTAssertFalse(filter.matches(unnamed))
        XCTAssertTrue(filter.matches(unknownVendor))

        filter = BLEDeviceFilter(vendor: "Apple")
        XCTAssertTrue(filter.matches(apple))
        XCTAssertFalse(filter.matches(unnamed))
        XCTAssertFalse(filter.matches(unknownVendor))

        filter = BLEDeviceFilter(serviceUUID: "180D")
        XCTAssertFalse(filter.matches(apple))
        XCTAssertTrue(filter.matches(unnamed))
        XCTAssertFalse(filter.matches(unknownVendor))

        filter = BLEDeviceFilter(hideUnnamed: true, onlyConnectable: true, vendor: "Apple", serviceUUID: "180F")
        XCTAssertTrue(filter.matches(apple))
        XCTAssertFalse(filter.matches(unnamed))
        XCTAssertFalse(filter.matches(unknownVendor))
        XCTAssertTrue(filter.isActive)
    }

    @MainActor
    func testBluetoothAliasPersistsAndRSSIHistoryIsThrottledAndCapped() {
        let defaults = UserDefaults.standard
        let key = BluetoothScanner.customNamesKey
        let previous = defaults.object(forKey: key)
        defer {
            if let previous { defaults.set(previous, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        defaults.removeObject(forKey: key)

        let id = UUID()
        let first = BluetoothScanner()
        XCTAssertNil(first.alias(for: id))
        first.renameDevice(id, to: "  Living Room Beacon  ")
        XCTAssertEqual(first.alias(for: id), "Living Room Beacon")
        let stored = defaults.dictionary(forKey: key) as? [String: String]
        XCTAssertEqual(stored?[id.uuidString], "Living Room Beacon")

        // A freshly created scanner restores the persisted alias.
        let second = BluetoothScanner()
        XCTAssertEqual(second.alias(for: id), "Living Room Beacon")
        second.renameDevice(id, to: "   ")
        XCTAssertNil(second.alias(for: id))
        XCTAssertTrue((defaults.dictionary(forKey: key) as? [String: String] ?? [:]).isEmpty)

        // RSSI history: one sample per second, negative values only, latest 60 kept.
        let historyID = UUID()
        let start = Date(timeIntervalSince1970: 1_000_000)
        second.recordRSSISample(id: historyID, rssi: -60, at: start)
        XCTAssertEqual(second.rssiHistory(for: historyID).map(\.rssi), [-60])

        second.recordRSSISample(id: historyID, rssi: -50, at: start.addingTimeInterval(0.4))
        XCTAssertEqual(second.rssiHistory(for: historyID).map(\.rssi), [-60], "Samples within one second are throttled")

        second.recordRSSISample(id: historyID, rssi: -55, at: start.addingTimeInterval(1.05))
        XCTAssertEqual(second.rssiHistory(for: historyID).map(\.rssi), [-60, -55])

        second.recordRSSISample(id: historyID, rssi: 0, at: start.addingTimeInterval(2.2))
        second.recordRSSISample(id: historyID, rssi: 127, at: start.addingTimeInterval(3.3))
        XCTAssertEqual(second.rssiHistory(for: historyID).count, 2, "Invalid RSSI sentinels are ignored")

        for index in 0..<70 {
            second.recordRSSISample(id: historyID, rssi: -40 - (index % 20), at: start.addingTimeInterval(10 + Double(index) * 1.1))
        }
        let history = second.rssiHistory(for: historyID)
        XCTAssertEqual(history.count, 60)
        XCTAssertEqual(history.last?.rssi, -40 - (69 % 20))

        second.clear()
        XCTAssertTrue(second.rssiHistory(for: historyID).isEmpty)
        // Clearing keeps persisted aliases.
        XCTAssertEqual(second.alias(for: UUID()), nil)
    }
}
