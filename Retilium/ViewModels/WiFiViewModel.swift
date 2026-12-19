import Foundation
import Observation
import CoreLocation

@MainActor
@Observable
final class WiFiViewModel {
    var current: WiFiCurrent?
    var history: [RSSISample] = []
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

    init() {
        let manager = CLLocationManager()
        locationManager = manager
        locationStatus = manager.authorizationStatus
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
        let status = locationManager.authorizationStatus
        locationStatus = status
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func refreshCurrent() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let snapshot = await WiFiService.currentAsync()
        let status = locationManager.authorizationStatus
        if status != locationStatus { locationStatus = status }
        isRefreshing = false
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
                if output.networks.isEmpty, output.rawNetworkCount > 0 {
                    self.scanNotice = L("系统返回了 \(output.rawNetworkCount) 个网络，但隐藏了名称与 BSSID。请允许 Retilium 使用“位置”权限后重新扫描。", "macOS returned \(output.rawNetworkCount) networks but hid their names and BSSIDs. Allow Retilium to use Location, then scan again.")
                } else if output.networks.isEmpty {
                    self.scanNotice = L("附近没有发现可用的 Wi-Fi 网络。", "No Wi-Fi networks were found nearby.")
                }
            } catch {
                guard let self, self.scanGeneration == generation else { return }
                self.isScanningNearby = false
                self.hasScannedNearby = true
                self.scanError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func cancelNearbyScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        isScanningNearby = false
    }
}
