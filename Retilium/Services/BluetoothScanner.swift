import Foundation
import Observation
import CoreBluetooth

/// Live BLE scanner exposed directly as an observable view model.
///
/// CoreBluetooth delivers callbacks on the main queue. Delegate methods are declared `nonisolated`
/// to satisfy the Objective-C protocols under Swift 6, then hop onto the main actor synchronously via
/// `MainActor.assumeIsolated`. Advertisements are coalesced into ~2 UI updates per second so a busy
/// radio environment does not cause constant SwiftUI re-renders. The raw advertisement counter is
/// kept outside observation and only published on flush.
@MainActor
@Observable
final class BluetoothScanner: NSObject, CBCentralManagerDelegate {
    var availability: BluetoothAvailability = .idle
    var devices: [BLEDevice] = []
    var isScanning = false
    var wantsScanning = false
    var lastFlush: Date?
    var totalAdvertisements = 0
    var scanStartedAt: Date?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var store: [UUID: BLEDevice] = [:]
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private var advertisementCounter = 0
    @ObservationIgnored private var authorizationSyncTask: Task<Void, Never>?
    @ObservationIgnored private var authorizationSyncGeneration = 0
    @ObservationIgnored private var staleRecoveryAttempts = 0
    /// Rolling RSSI samples per device (about one per second, up to 60 per device).
    @ObservationIgnored private var rssiHistoryByDevice: [UUID: [RSSISample]] = [:]
    @ObservationIgnored private var lastRSSISampleAt: [UUID: Date] = [:]
    /// Persisted custom device names keyed by UUID string.
    @ObservationIgnored private var customNames: [String: String] = BluetoothScanner.storedCustomNames()

    static let customNamesKey = "settings.bluetooth.names"

    private static func storedCustomNames() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: customNamesKey) as? [String: String]) ?? [:]
    }

    override init() {
        super.init()
    }

    /// Creating `CBCentralManager` triggers the system Bluetooth permission prompt, so it is
    /// deferred until the user actually opens the Bluetooth scanner or starts a scan.
    private func ensureCentral() {
        guard central == nil else { return }
        availability = .unknown
        central = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
    }

    // MARK: Controls

    /// Re-reads the system Bluetooth authorization / controller state without prompting.
    /// Called when the app becomes active (for example after changing Settings) and when the
    /// Bluetooth page appears, so an approval made in System Settings takes effect immediately.
    func refreshFromSystem() {
        authorizationSyncGeneration += 1
        staleRecoveryAttempts = 0
        let generation = authorizationSyncGeneration
        syncWithSystem()
        scheduleAuthorizationRecheck(
            generation: generation,
            delays: [.milliseconds(450), .seconds(1.2)]
        )
    }

    private func syncWithSystem() {
        let authorization = CBManager.authorization
        if authorization == .denied || authorization == .restricted {
            if availability != .unauthorized {
                availability = .unauthorized
                isScanning = false
                scanStartedAt = nil
            }
            return
        }
        if let central {
            // A manager created while access was denied can keep reporting `.unauthorized`
            // even after Bluetooth is allowed in System Settings. Recreate it in that case.
            if central.state == .unauthorized, authorization == .allowedAlways {
                if staleRecoveryAttempts < 2 {
                    staleRecoveryAttempts += 1
                    central.stopScan()
                    self.central = nil
                    isScanning = false
                    scanStartedAt = nil
                    ensureCentral()
                    return
                }
            }
            handleStateUpdate(central)
        } else if authorization == .allowedAlways {
            if wantsScanning {
                ensureCentral()
            } else if availability == .unauthorized {
                availability = .idle
            }
        } else if authorization == .notDetermined, availability == .unauthorized {
            availability = .idle
        }
    }

    private func scheduleAuthorizationRecheck(generation: Int, delays: [Duration]) {
        authorizationSyncTask?.cancel()
        authorizationSyncTask = Task { [weak self] in
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.authorizationSyncGeneration == generation else { return }
                self.syncWithSystem()
            }
        }
    }

    func startScanning() {
        wantsScanning = true
        let authorization = CBManager.authorization
        if authorization == .denied || authorization == .restricted {
            availability = .unauthorized
            isScanning = false
            scanStartedAt = nil
            return
        }
        ensureCentral()
        beginScanIfPossible()
    }

    func stopScanning() {
        wantsScanning = false
        central?.stopScan()
        isScanning = false
        scanStartedAt = nil
        flushNow()
    }

    func restart() {
        flushTask?.cancel()
        flushTask = nil
        store.removeAll()
        devices.removeAll()
        rssiHistoryByDevice.removeAll()
        lastRSSISampleAt.removeAll()
        advertisementCounter = 0
        totalAdvertisements = 0
        lastFlush = nil
        scanStartedAt = nil
        wantsScanning = true
        let authorization = CBManager.authorization
        if authorization == .denied || authorization == .restricted {
            availability = .unauthorized
            isScanning = false
            return
        }
        ensureCentral()
        if let central, central.state == .poweredOn {
            if central.isScanning { central.stopScan() }
            isScanning = false
            beginScanIfPossible()
        }
    }

    func clear() {
        flushTask?.cancel()
        flushTask = nil
        store.removeAll()
        devices.removeAll()
        rssiHistoryByDevice.removeAll()
        lastRSSISampleAt.removeAll()
        advertisementCounter = 0
        totalAdvertisements = 0
        lastFlush = nil
    }

    // MARK: Custom names & RSSI history

    func alias(for id: UUID) -> String? {
        customNames[id.uuidString]
    }

    /// Renames a BLE device (persisted). Empty / whitespace-only names restore the broadcast name.
    func renameDevice(_ id: UUID, to rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            customNames.removeValue(forKey: id.uuidString)
        } else {
            customNames[id.uuidString] = trimmed
        }
        UserDefaults.standard.set(customNames, forKey: Self.customNamesKey)
        if var existing = store[id] {
            existing.customName = trimmed.isEmpty ? nil : trimmed
            store[id] = existing
        }
        flushNow()
    }

    /// Returns the rolling RSSI samples collected for a device (oldest first).
    func rssiHistory(for id: UUID) -> [RSSISample] {
        rssiHistoryByDevice[id] ?? []
    }

    /// Records at most one RSSI sample per second per device, keeping the latest 60 samples.
    func recordRSSISample(id: UUID, rssi: Int, at now: Date) {
        guard rssi < 0 else { return }
        if let last = lastRSSISampleAt[id], now.timeIntervalSince(last) < 1.0 { return }
        lastRSSISampleAt[id] = now
        var samples = rssiHistoryByDevice[id] ?? []
        samples.append(RSSISample(date: now, rssi: rssi))
        if samples.count > 60 { samples.removeFirst(samples.count - 60) }
        rssiHistoryByDevice[id] = samples
    }

    private func beginScanIfPossible() {
        guard wantsScanning, let central, central.state == .poweredOn, !central.isScanning else { return }
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        isScanning = true
        if scanStartedAt == nil { scanStartedAt = Date() }
    }

    // MARK: Delegate (nonisolated → main actor)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // CoreBluetooth calls back on the main queue (we pass `.main` when creating the manager),
        // so it is safe to assert main-actor isolation synchronously. `nonisolated(unsafe)` only
        // tells the compiler about that runtime guarantee for the non-Sendable CoreBluetooth object.
        nonisolated(unsafe) let central = central
        MainActor.assumeIsolated {
            self.handleStateUpdate(central)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssiValue = RSSI.intValue
        nonisolated(unsafe) let peripheral = peripheral
        nonisolated(unsafe) let advertisementData = advertisementData
        MainActor.assumeIsolated {
            self.handleDiscovery(peripheral: peripheral, advertisementData: advertisementData, rssi: rssiValue)
        }
    }

    // MARK: Main-actor handling

    private func handleStateUpdate(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            availability = .poweredOn
            staleRecoveryAttempts = 0
            beginScanIfPossible()
        case .poweredOff:
            availability = .poweredOff
            isScanning = false
            scanStartedAt = nil
        case .unauthorized:
            availability = .unauthorized
            isScanning = false
            scanStartedAt = nil
            if CBManager.authorization == .allowedAlways {
                let generation = authorizationSyncGeneration
                scheduleAuthorizationRecheck(generation: generation, delays: [.milliseconds(500)])
            }
        case .unsupported:
            availability = .unsupported
            isScanning = false
            scanStartedAt = nil
        case .resetting:
            availability = .resetting
            isScanning = false
            scanStartedAt = nil
        case .unknown:
            availability = .unknown
            isScanning = false
            scanStartedAt = nil
        @unknown default:
            availability = .unknown
            isScanning = false
            scanStartedAt = nil
        }
    }

    private func handleDiscovery(peripheral: CBPeripheral, advertisementData: [String: Any], rssi: Int) {
        // 127 is the CoreBluetooth sentinel for "RSSI not available".
        guard rssi != 127, rssi < 0 || rssi == 0 else { return }
        let now = Date()
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let advertisedName = localName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String? = {
            if let advertisedName, !advertisedName.isEmpty { return advertisedName }
            if let name = peripheral.name, !name.isEmpty { return name }
            return nil
        }()

        let txPower = (advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber)?.intValue
        let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        var manufacturerID: Int?
        if let manufacturerData, manufacturerData.count >= 2 {
            manufacturerID = Int(manufacturerData[manufacturerData.startIndex])
                | (Int(manufacturerData[manufacturerData.startIndex + 1]) << 8)
        }
        let manufacturerHex = manufacturerData?.map { String(format: "%02X", $0) }.joined(separator: " ") ?? ""
        let serviceUUIDs = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        let overflowUUIDs = ((advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        let solicitedUUIDs = ((advertisementData[CBAdvertisementDataSolicitedServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        let rawServiceData = (advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data]) ?? [:]
        var serviceData: [String: String] = [:]
        for (uuid, data) in rawServiceData {
            serviceData[uuid.uuidString] = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        }
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? false

        advertisementCounter += 1
        recordRSSISample(id: peripheral.identifier, rssi: rssi, at: now)

        if var existing = store[peripheral.identifier] {
            if let resolvedName, !resolvedName.isEmpty { existing.name = resolvedName }
            if let advertisedName, !advertisedName.isEmpty { existing.localName = advertisedName }
            existing.rssi = rssi
            existing.rssiSum += rssi
            existing.rssiMin = min(existing.rssiMin ?? rssi, rssi)
            existing.rssiMax = max(existing.rssiMax ?? rssi, rssi)
            if let txPower { existing.txPower = txPower }
            if let manufacturerID { existing.manufacturerID = manufacturerID }
            if !manufacturerHex.isEmpty { existing.manufacturerDataHex = manufacturerHex }
            var merged = existing.serviceUUIDs
            for uuid in serviceUUIDs + overflowUUIDs where !merged.contains(uuid) {
                merged.append(uuid)
            }
            existing.serviceUUIDs = merged
            for uuid in solicitedUUIDs where !existing.solicitedServiceUUIDs.contains(uuid) {
                existing.solicitedServiceUUIDs.append(uuid)
            }
            for (uuid, hex) in serviceData {
                existing.serviceDataHex[uuid] = hex
            }
            existing.isConnectable = existing.isConnectable || connectable
            existing.lastSeen = now
            existing.advertisementCount += 1
            store[peripheral.identifier] = existing
        } else {
            store[peripheral.identifier] = BLEDevice(
                id: peripheral.identifier,
                name: resolvedName,
                rssi: rssi,
                txPower: txPower,
                manufacturerID: manufacturerID,
                manufacturerDataHex: manufacturerHex,
                serviceUUIDs: serviceUUIDs + overflowUUIDs,
                isConnectable: connectable,
                firstSeen: now,
                lastSeen: now,
                advertisementCount: 1,
                localName: (advertisedName?.isEmpty ?? true) ? nil : advertisedName,
                serviceDataHex: serviceData,
                solicitedServiceUUIDs: solicitedUUIDs,
                rssiSum: rssi,
                rssiMin: rssi,
                rssiMax: rssi
            )
        }

        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flushNow()
        }
    }

    private func flushNow() {
        flushTask?.cancel()
        flushTask = nil
        if totalAdvertisements != advertisementCounter {
            totalAdvertisements = advertisementCounter
        }
        guard !store.isEmpty || !devices.isEmpty else { return }
        devices = store.values.map { value in
            var device = value
            device.customName = customNames[device.id.uuidString]
            return device
        }.sorted { lhs, rhs in
            if lhs.rssi != rhs.rssi { return lhs.rssi > rhs.rssi }
            if lhs.lastSeen != rhs.lastSeen { return lhs.lastSeen > rhs.lastSeen }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        lastFlush = Date()
    }
}
