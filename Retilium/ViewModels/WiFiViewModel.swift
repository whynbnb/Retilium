import Foundation
import Observation
import CoreLocation

@MainActor
@Observable
final class WiFiViewModel: NSObject, CLLocationManagerDelegate {
    var current: WiFiCurrent?
    var history: [RSSISample] = []
    /// Recent BSSID changes while monitoring the current connection (newest first).
    var roamingEvents: [RoamingEvent] = []
    var nearby: [WiFiNetwork] = []
    var isScanningNearby = false
    var hasScannedNearby = false
    var nearbyScannedAt: Date?
    var scanError: String?
    var scanNotice: String?
    var isRefreshing = false
    var locationStatus: CLAuthorizationStatus

    @ObservationIgnored private let locationManager: CLLocationManager
    @ObservationIgnored private var lastSampleAt: Date?
    @ObservationIgnored private var lastBSSID: String?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanGeneration = 0
    /// The user pressed Scan while authorization was still undecided; run the scan once a
    /// decision arrives.
    @ObservationIgnored private var pendingNearbyScanAfterAuthorization = false
    /// A scan ran without usable Location access (hidden names or an empty result), so granting
    /// Location later should refresh the results automatically instead of leaving stale guidance.
    @ObservationIgnored private var shouldRescanNearbyAfterAuthorization = false
    @ObservationIgnored private var authorizationRescanTask: Task<Void, Never>?

    override init() {
        let manager = CLLocationManager()
        locationManager = manager
        locationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    var isLocationAuthorized: Bool {
        locationStatus == .authorizedAlways
    }

    var isLocationDenied: Bool {
        locationStatus == .denied || locationStatus == .restricted
    }

    var isConnected: Bool {
        guard let current, current.isPowerOn, current.isAssociated else { return false }
        return true
    }

    func requestLocationPermission() {
        refreshPermissionStatus()
        if locationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    /// Re-reads the system Location decision without prompting. Call on app activation so a
    /// change made in System Settings updates the UI even if the delegate callback was missed.
    func refreshPermissionStatus() {
        handleAuthorizationChange(locationManager.authorizationStatus)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Deliver on the main actor asynchronously so the callback is safe even if CoreLocation
        // invokes it from a different queue.
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        let wasAuthorized = isLocationAuthorized
        locationStatus = status
        let authorized = isLocationAuthorized
        if authorized {
            if !wasAuthorized {
                // Drop stale "Location access required" guidance from a previous scan.
                scanNotice = nil
                scanError = nil
            }
            let needsScan = pendingNearbyScanAfterAuthorization || shouldRescanNearbyAfterAuthorization
            pendingNearbyScanAfterAuthorization = false
            shouldRescanNearbyAfterAuthorization = false
            if needsScan {
                if isScanningNearby {
                    // The in-flight scan may have started before access was granted; keep the
                    // follow-up request so it is honoured once that scan finishes.
                    shouldRescanNearbyAfterAuthorization = true
                } else if current?.isPowerOn != false {
                    scheduleAuthorizationRescan()
                }
            } else if !wasAuthorized, current?.hasName == false {
                // The current snapshot was taken while names were redacted; refresh it soon.
                Task { [weak self] in await self?.refreshCurrent() }
            }
        } else if status == .denied || status == .restricted {
            if pendingNearbyScanAfterAuthorization {
                pendingNearbyScanAfterAuthorization = false
                if !isScanningNearby, current?.isPowerOn != false {
                    scheduleAuthorizationRescan()
                }
            }
        }
    }

    private func scheduleAuthorizationRescan() {
        authorizationRescanTask?.cancel()
        authorizationRescanTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self, !self.isScanningNearby else { return }
            self.scanNearby()
        }
    }

    func refreshCurrent() async {
        refreshPermissionStatus()
        guard !isRefreshing else { return }
        isRefreshing = true
        let snapshot = await WiFiService.currentAsync()
        isRefreshing = false
        let previous = current
        // Only publish when something actually changed; otherwise the 1-second poll would
        // invalidate every view observing this model and cause periodic scroll hitching.
        if current != snapshot { current = snapshot }
        guard let snapshot, snapshot.isPowerOn, snapshot.isAssociated, snapshot.rssi < 0 else {
            if snapshot?.isPowerOn == false || snapshot?.isAssociated == false {
                if !history.isEmpty { history = [] }
                lastSampleAt = nil
                lastBSSID = nil
            }
            return
        }
        if lastBSSID != snapshot.bssid {
            if let previousBSSID = lastBSSID, previousBSSID != snapshot.bssid {
                let event = RoamingEvent(
                    date: Date(),
                    fromSSID: previous?.ssid,
                    fromBSSID: previousBSSID,
                    fromRSSI: previous?.rssi,
                    toSSID: snapshot.ssid,
                    toBSSID: snapshot.bssid,
                    toRSSI: snapshot.rssi
                )
                roamingEvents.insert(event, at: 0)
                if roamingEvents.count > 30 {
                    roamingEvents.removeLast(roamingEvents.count - 30)
                }
            }
            if !history.isEmpty { history = [] }
            lastSampleAt = nil
            lastBSSID = snapshot.bssid
        }
        let now = Date()
        let shouldAppend = lastSampleAt == nil
            || history.last?.rssi != snapshot.rssi
            || now.timeIntervalSince(lastSampleAt ?? .distantPast) >= 2.0
        if shouldAppend {
            history.append(RSSISample(date: now, rssi: snapshot.rssi))
            if history.count > 48 { history.removeFirst(history.count - 48) }
            lastSampleAt = now
        }
    }

    func scanNearby() {
        guard !isScanningNearby else { return }
        refreshPermissionStatus()
        if locationStatus == .notDetermined {
            // Ask first and start the scan automatically once the user answers the prompt.
            pendingNearbyScanAfterAuthorization = true
            locationManager.requestWhenInUseAuthorization()
            return
        }
        shouldRescanNearbyAfterAuthorization = false
        isScanningNearby = true
        scanError = nil
        scanNotice = nil
        scanGeneration += 1
        let generation = scanGeneration
        scanTask = Task { [weak self] in
            do {
                let output = try await WiFiService.scanNearby()
                guard let self, self.scanGeneration == generation else { return }
                self.nearby = output.networks
                if let fresh = output.current { self.current = fresh }
                self.nearbyScannedAt = Date()
                self.hasScannedNearby = true
                self.isScanningNearby = false
                self.scanError = nil
                // Access granted while this scan was in flight: if it still produced nothing
                // useful, run it once more now that Location is available.
                let followUpAfterMidScanGrant = self.isLocationAuthorized
                    && self.shouldRescanNearbyAfterAuthorization
                    && output.networks.isEmpty
                if !output.networks.isEmpty, self.isLocationAuthorized {
                    self.shouldRescanNearbyAfterAuthorization = false
                }
                if output.networks.isEmpty, output.rawNetworkCount > 0 {
                    if self.isLocationAuthorized {
                        self.scanNotice = L("系统返回了 \(output.rawNetworkCount) 个网络，但隐藏了名称与 BSSID。请确认 Retilium 已获得“位置”权限后重新扫描。", "macOS returned \(output.rawNetworkCount) networks but hid their names and BSSIDs. Make sure Retilium has Location access, then scan again.")
                    } else {
                        self.shouldRescanNearbyAfterAuthorization = true
                        self.scanNotice = L("系统返回了 \(output.rawNetworkCount) 个网络，但隐藏了名称与 BSSID。请允许 Retilium 使用“位置”权限，授权后会自动重新扫描。", "macOS returned \(output.rawNetworkCount) networks but hid their names and BSSIDs. Allow Retilium to use Location; scanning resumes automatically after you grant access.")
                    }
                } else if output.networks.isEmpty {
                    if self.isLocationAuthorized {
                        self.scanNotice = L("附近没有发现可用的 Wi-Fi 网络。", "No Wi-Fi networks were found nearby.")
                    } else {
                        self.shouldRescanNearbyAfterAuthorization = true
                        self.scanNotice = L("未获得附近网络名称：macOS 需要“位置”权限才会返回 SSID 与 BSSID。请允许位置访问，授权后会自动重新扫描。", "Nearby network names are unavailable: macOS requires Location access to return SSIDs and BSSIDs. Allow Location access and the scan will resume automatically.")
                    }
                }
                if followUpAfterMidScanGrant {
                    self.shouldRescanNearbyAfterAuthorization = false
                    self.scanNotice = nil
                    self.scheduleAuthorizationRescan()
                }
            } catch {
                guard let self, self.scanGeneration == generation else { return }
                self.isScanningNearby = false
                self.hasScannedNearby = true
                if !self.isLocationAuthorized { self.shouldRescanNearbyAfterAuthorization = true }
                self.scanError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func clearRoamingEvents() {
        roamingEvents = []
    }

    func cancelNearbyScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        isScanningNearby = false
    }
}
