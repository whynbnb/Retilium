import Foundation
import Observation

enum DeviceSort: String, CaseIterable, Identifiable {
    case ip
    case name
    case ports
    case latency

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ip: L("按 IP 地址", "By IP Address")
        case .name: L("按名称", "By Name")
        case .ports: L("按开放端口数", "By Open Ports")
        case .latency: L("按延迟", "By Latency")
        }
    }
}

@MainActor
@Observable
final class LANScannerViewModel {
    // Interface selection
    var interfaces: [LANInterface] = []
    var allInterfaces: [NetworkInterfaceInfo] = []
    var localIPs: Set<String> = []
    var selectedInterfaceID: String?
    var profile: ScanProfile = .balanced
    /// Whether this Mac's own addresses on the scanned subnet are shown in results.
    /// Persisted in `UserDefaults` (`settings.lan.includeLocal`) and enabled by default.
    var includeLocalHosts: Bool = LANScannerViewModel.storedIncludeLocalHosts() {
        didSet {
            guard includeLocalHosts != oldValue else { return }
            UserDefaults.standard.set(includeLocalHosts, forKey: Self.includeLocalHostsKey)
            guard let lastScan else { return }
            devices = visibleDevices(lastScan.devices)
            if let selectedDeviceID, !devices.contains(where: { $0.ip == selectedDeviceID }) {
                self.selectedDeviceID = nil
                cancelDetailScan()
            }
        }
    }

    static let includeLocalHostsKey = "settings.lan.includeLocal"
    static let aliasesKey = "settings.lan.aliases"
    static let autoScanEnabledKey = "settings.lan.autoScan"
    static let autoScanIntervalKey = "settings.lan.autoScanInterval"
    static let notifyChangesKey = "settings.lan.notifyChanges"

    /// Whether LAN watch mode periodically rescans the selected subnet. Persisted and off by default.
    var autoScanEnabled: Bool = LANScannerViewModel.storedBool(autoScanEnabledKey, default: false) {
        didSet {
            guard autoScanEnabled != oldValue else { return }
            UserDefaults.standard.set(autoScanEnabled, forKey: Self.autoScanEnabledKey)
            if autoScanEnabled {
                if notifyOnChanges {
                    let requester = notificationAuthorizationRequester
                    Task { _ = await requester() }
                }
                restartAutoScanLoop()
            } else {
                autoScanTask?.cancel()
                autoScanTask = nil
            }
        }
    }

    /// Rescan cadence for watch mode. Persisted; defaults to one minute.
    var autoScanInterval: AutoScanInterval = LANScannerViewModel.storedInterval() {
        didSet {
            guard autoScanInterval != oldValue else { return }
            UserDefaults.standard.set(autoScanInterval.rawValue, forKey: Self.autoScanIntervalKey)
            if autoScanEnabled { restartAutoScanLoop() }
        }
    }

    /// Whether watch mode sends a local notification when devices or ports change. Persisted; on by default.
    var notifyOnChanges: Bool = LANScannerViewModel.storedBool(notifyChangesKey, default: true) {
        didSet {
            guard notifyOnChanges != oldValue else { return }
            UserDefaults.standard.set(notifyOnChanges, forKey: Self.notifyChangesKey)
            if notifyOnChanges, autoScanEnabled {
                let requester = notificationAuthorizationRequester
                Task { _ = await requester() }
            }
        }
    }

    /// Injectable for tests so enabling watch mode does not trigger a system notification prompt.
    @ObservationIgnored var notificationAuthorizationRequester: @Sendable () async -> Bool = {
        await LANChangeNotifier.requestAuthorization()
    }

    private static func storedIncludeLocalHosts() -> Bool {
        storedBool(includeLocalHostsKey, default: true)
    }

    private static func storedBool(_ key: String, default fallback: Bool) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    private static func storedInterval() -> AutoScanInterval {
        let defaults = UserDefaults.standard
        guard let stored = defaults.object(forKey: autoScanIntervalKey) as? Int,
              let interval = AutoScanInterval(rawValue: stored) else { return .oneMinute }
        return interval
    }

    private static func storedAliases() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: aliasesKey) as? [String: String]) ?? [:]
    }

    // Scan state
    var devices: [DiscoveredDevice] = []
    var isScanning = false
    var progress: Double = 0
    var progressMessage = ""
    var lastScan: LANScanResult?
    var errorMessage: String?
    /// Transient status line shown after quick actions (e.g. Wake-on-LAN sent, text copied).
    var actionNotice: String?
    var hasAutoScanned = false
    /// Known-device history change markers for the latest scan.
    var newDeviceKeys: Set<String> = []
    var returningDeviceKeys: Set<String> = []
    var addedPortsByKey: [String: [Int]] = [:]
    /// Previously seen devices on the current subnet that were absent from the latest scan.
    var offlineDevices: [KnownDeviceRecord] = []
    /// Saved scan snapshots (newest first), persisted as JSON files.
    var snapshots: [ScanSnapshot] = []
    /// Inferred Local Network privacy status (macOS 15+). `unknown` means the system has not
    /// decided yet, e.g. the prompt is still showing.
    var localNetworkStatus: LocalNetworkAuthorization = .unknown

    // List controls
    var selectedDeviceID: String?
    var searchText = ""
    var onlyWithOpenPorts = false
    var sortMode: DeviceSort = .ip

    // Per-device deep port scan
    var detailPreset: PortScanPreset = .common
    var detailCustomText = "80, 443, 8000-8100"
    var detailIsScanning = false
    var detailProgress: Double = 0
    var detailMessage = ""
    var detailDeviceIP: String?
    var detailError: String?
    var detailResultCount = 0
    var detailScannedPortCount = 0

    // On-demand service fingerprint scan for the selected device
    var fingerprintIsScanning = false
    var fingerprintMessage = ""
    var fingerprintDeviceIP: String?
    var fingerprintError: String?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var cancellation: ScanCancellation?
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private var detailCancellation: ScanCancellation?
    @ObservationIgnored private var fingerprintTask: Task<Void, Never>?
    @ObservationIgnored private var fingerprintCancellation: ScanCancellation?
    @ObservationIgnored private var localNetworkMonitor: LocalNetworkMonitor?
    @ObservationIgnored private var rescanAfterLocalNetworkGrant = false
    @ObservationIgnored private var actionNoticeTask: Task<Void, Never>?
    @ObservationIgnored private var historyRecords: [String: KnownDeviceRecord] = DeviceHistoryStore.load()
    @ObservationIgnored private var previousScanKeys: Set<String> = []
    @ObservationIgnored private var autoScanTask: Task<Void, Never>?
    @ObservationIgnored private let snapshotDirectory: URL

    init(snapshotDirectory: URL = ScanSnapshotStore.defaultDirectory()) {
        self.snapshotDirectory = snapshotDirectory
        self.snapshots = ScanSnapshotStore.load(from: snapshotDirectory)
    }
    /// Persisted custom display names keyed by `DiscoveredDevice.aliasKey` (MAC or IP).
    @ObservationIgnored private var aliases: [String: String] = LANScannerViewModel.storedAliases()

    var selectedInterface: LANInterface? {
        interfaces.first { $0.id == selectedInterfaceID }
    }

    var selectedDevice: DiscoveredDevice? {
        guard let selectedDeviceID else { return nil }
        return devices.first { $0.ip == selectedDeviceID }
    }

    var supportedInterfaces: [LANInterface] {
        interfaces.filter(\.isSupported)
    }

    /// This Mac's own interface addresses; the scanner keeps only those inside the scanned subnet
    /// and flags them as local entries. They are scanned regardless of `includeLocalHosts` so the
    /// checkbox can show or hide them instantly without rescanning.
    private var localHostInfos: [LocalHostInfo] {
        let hostname = NetworkInfoService.localBonjourHostName()
        let identification = DeviceIdentification.localMachineIdentification()
        return allInterfaces
            .filter { $0.isUp && $0.isRunning && !$0.isLoopback && !$0.isPointToPoint }
            .flatMap { iface in
                iface.ipv4.map { net in
                    LocalHostInfo(
                        ip: net.addressString,
                        macAddress: iface.macAddress,
                        interfaceName: iface.name,
                        interfaceDisplayName: iface.displayName,
                        hostname: hostname,
                        identification: identification
                    )
                }
            }
    }

    /// Overlays persisted custom names onto a list of devices.
    private func applyAliases(_ list: [DiscoveredDevice]) -> [DiscoveredDevice] {
        list.map { device in
            var copy = device
            copy.customName = aliases[device.aliasKey]
            return copy
        }
    }

    /// Applies persisted custom names and the "Include This Mac" option to a full scan result.
    private func visibleDevices(_ all: [DiscoveredDevice]) -> [DiscoveredDevice] {
        let named = applyAliases(all)
        return includeLocalHosts ? named : named.filter { !$0.isLocal }
    }

    var filteredDevices: [DiscoveredDevice] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var list = devices.filter { device in
            if onlyWithOpenPorts, device.openPorts.isEmpty { return false }
            guard !query.isEmpty else { return true }
            if device.displayName.lowercased().contains(query) { return true }
            if device.ip.contains(query) { return true }
            if (device.hostname ?? "").lowercased().contains(query) { return true }
            if (device.vendor ?? "").lowercased().contains(query) { return true }
            if (device.macAddress ?? "").lowercased().contains(query) { return true }
            if (device.customName ?? "").lowercased().contains(query) { return true }
            if (device.dnsName ?? "").lowercased().contains(query) { return true }
            if (device.mdnsName ?? "").lowercased().contains(query) { return true }
            if (device.smbName ?? "").lowercased().contains(query) { return true }
            if (device.smbDomain ?? "").lowercased().contains(query) { return true }
            if (device.identification ?? "").lowercased().contains(query) { return true }
            if device.ipv6LinkLocal.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return true }
            if device.ipv6Global.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return true }
            if device.openPorts.contains(where: { String($0.port).contains(query) || $0.displayService.lowercased().contains(query) }) { return true }
            if device.bonjourServices.contains(where: { $0.cleanedName.lowercased().contains(query) || $0.friendlyType.lowercased().contains(query) }) { return true }
            return false
        }
        switch sortMode {
        case .ip:
            list.sort { (IPv4.parse($0.ip) ?? 0) < (IPv4.parse($1.ip) ?? 0) }
        case .name:
            list.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .ports:
            list.sort { lhs, rhs in
                if lhs.openPorts.count != rhs.openPorts.count { return lhs.openPorts.count > rhs.openPorts.count }
                return (IPv4.parse(lhs.ip) ?? 0) < (IPv4.parse(rhs.ip) ?? 0)
            }
        case .latency:
            list.sort { lhs, rhs in
                switch (lhs.latencyMS, rhs.latencyMS) {
                case let (l?, r?): return l < r
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (IPv4.parse(lhs.ip) ?? 0) < (IPv4.parse(rhs.ip) ?? 0)
                }
            }
        }
        return list
    }

    var totalOpenPorts: Int {
        devices.reduce(0) { $0 + $1.openPorts.count }
    }

    var gatewayDevice: DiscoveredDevice? {
        devices.first(where: \.isGateway)
    }

    // MARK: Lifecycle

    func onAppear() async {
        await reloadInterfaces()
        ensureLocalNetworkMonitor()
        if autoScanEnabled, autoScanTask == nil {
            restartAutoScanLoop()
        }
        if !hasAutoScanned {
            hasAutoScanned = true
            if selectedInterface?.isSupported == true {
                startScan()
            }
        }
    }

    // MARK: Watch mode

    /// Starts or restarts the periodic background rescan loop. The task sleeps between scans and
    /// skips a tick while a scan is already running or Local Network access is denied.
    private func restartAutoScanLoop() {
        autoScanTask?.cancel()
        autoScanTask = nil
        guard autoScanEnabled else { return }
        autoScanTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = self.autoScanInterval.seconds
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    return
                }
                guard !Task.isCancelled, self.autoScanEnabled else { return }
                guard !self.isScanning, self.selectedInterface?.isSupported == true else { continue }
                if self.localNetworkStatus == .denied { continue }
                self.startScan()
            }
        }
    }

    func reloadInterfaces() async {
        let snapshot = await NetworkInfoService.load()
        allInterfaces = snapshot.interfaces
        localIPs = snapshot.localIPv4Addresses
        let previous = selectedInterfaceID
        interfaces = snapshot.lanInterfaces()
        if let previous, interfaces.contains(where: { $0.id == previous }) {
            selectedInterfaceID = previous
        } else {
            selectedInterfaceID = interfaces.first(where: \.isSupported)?.id ?? interfaces.first?.id
        }
        if let selected = selectedInterface, !selected.isSupported {
            errorMessage = L("子网 \(selected.network.cidr) 包含 \(selected.network.hostCount) 台主机，超出单次快速扫描上限（4094）。请选择 /20 或更小的子网。", "Subnet \(selected.network.cidr) has \(selected.network.hostCount) hosts, above the 4094-host scan limit. Choose a /20 or smaller subnet.")
        } else if errorMessage != nil {
            errorMessage = nil
        }
    }

    func selectInterface(_ id: String) {
        guard id != selectedInterfaceID else { return }
        cancelScan(silent: true)
        cancelDetailScan()
        selectedInterfaceID = id
        selectedDeviceID = nil
        devices = []
        lastScan = nil
        progress = 0
        progressMessage = ""
        errorMessage = nil
        previousScanKeys = []
        newDeviceKeys = []
        returningDeviceKeys = []
        addedPortsByKey = [:]
        offlineDevices = []
        if selectedInterface?.isSupported == true {
            startScan()
        } else if let selected = selectedInterface {
            errorMessage = L("子网 \(selected.network.cidr) 包含 \(selected.network.hostCount) 台主机，超出单次快速扫描上限（4094）。", "Subnet \(selected.network.cidr) has \(selected.network.hostCount) hosts, above the 4094-host scan limit.")
        }
    }

    // MARK: Local Network permission

    private func ensureLocalNetworkMonitor() {
        guard localNetworkMonitor == nil else { return }
        let monitor = LocalNetworkMonitor { [weak self] status in
            Task { @MainActor [weak self] in
                self?.applyLocalNetworkStatus(status)
            }
        }
        localNetworkMonitor = monitor
        monitor.start()
    }

    /// Re-queues the Local Network authorization check. Call on app activation and from the
    /// permission banner's Re-check button so a decision made in System Settings is picked up.
    func refreshLocalNetworkPermission() {
        ensureLocalNetworkMonitor()
        localNetworkMonitor?.restart()
    }

    private func applyLocalNetworkStatus(_ status: LocalNetworkAuthorization) {
        let previous = localNetworkStatus
        guard status != previous else { return }
        localNetworkStatus = status
        guard status == .authorized else { return }
        let hadNoRemoteDevices = lastScan.map { scan in
            !scan.devices.contains { !$0.isLocal }
        } ?? false
        let shouldRescan = rescanAfterLocalNetworkGrant || (previous == .denied && hadNoRemoteDevices)
        guard shouldRescan else {
            rescanAfterLocalNetworkGrant = false
            return
        }
        if isScanning {
            // The in-flight scan may have started before access was granted; let finishScan
            // decide whether it needs one more pass.
            rescanAfterLocalNetworkGrant = true
        } else {
            rescanAfterLocalNetworkGrant = false
            if selectedInterface?.isSupported == true {
                startScan()
            }
        }
    }

    // MARK: Main LAN scan

    func startScan() {
        guard let interface = selectedInterface else {
            errorMessage = L("没有可用的网络接口", "No network interface available")
            return
        }
        guard interface.isSupported else {
            errorMessage = L("子网 \(interface.network.cidr) 过大（\(interface.network.hostCount) 台主机），请选择 /20 或更小的子网。", "Subnet \(interface.network.cidr) is too large (\(interface.network.hostCount) hosts). Choose a /20 or smaller subnet.")
            return
        }
        if localNetworkStatus != .authorized {
            // Remember that this pass may overlap the system permission prompt; finishScan
            // clears the flag if remote devices prove access is already working.
            rescanAfterLocalNetworkGrant = true
        }
        cancelScan(silent: true)
        cancelDetailScan()
        errorMessage = nil
        isScanning = true
        progress = 0
        progressMessage = L("正在准备扫描 \(interface.hostCount) 台主机…", "Preparing to scan \(interface.hostCount) hosts…")
        let token = ScanCancellation()
        cancellation = token
        let profile = self.profile
        let localIPs = self.localIPs
        let localHosts = self.localHostInfos

        scanTask = Task { [weak self] in
            let result = await LANScanner.scan(
                interface: interface,
                profile: profile,
                localIPs: localIPs,
                localHosts: localHosts,
                cancellation: token,
                onProgress: { [weak self] update in
                    await self?.applyProgress(update, token: token)
                }
            )
            guard !Task.isCancelled, let self, self.cancellation === token else { return }
            self.finishScan(result)
        }
    }

    private func applyProgress(_ update: LANScanProgress, token: ScanCancellation) {
        guard cancellation === token, isScanning else { return }
        progress = max(progress, min(update.fraction, 1))
        progressMessage = update.message
    }

    private func finishScan(_ result: LANScanResult) {
        let current = selectedInterface
        guard current?.id == result.interface.id else { return }
        cancellation = nil
        scanTask = nil
        // Keep the complete result (including this Mac when it was probed) in `lastScan` and
        // publish only the devices allowed by the persisted "Include This Mac" option.
        lastScan = result
        devices = visibleDevices(result.devices)
        let historyUpdate = DeviceHistory.update(
            history: historyRecords,
            devices: result.devices,
            previousScanKeys: previousScanKeys,
            subnet: result.interface.network.cidr,
            now: result.scannedAt
        )
        // Compare against the immediately previous scan before the baseline is replaced.
        let changeSummary = LANChangeSummary.compare(
            previousKeys: previousScanKeys,
            devices: result.devices,
            addedPorts: historyUpdate.addedPorts
        )
        let shouldNotify = autoScanEnabled && notifyOnChanges && !changeSummary.isEmpty
        historyRecords = historyUpdate.records
        DeviceHistoryStore.save(historyRecords)
        newDeviceKeys = historyUpdate.newKeys
        returningDeviceKeys = historyUpdate.returningKeys
        addedPortsByKey = historyUpdate.addedPorts
        offlineDevices = historyUpdate.offline
        previousScanKeys = historyUpdate.currentKeys
        if shouldNotify {
            Task { await LANChangeNotifier.notify(changeSummary) }
        }
        isScanning = false
        progress = 1
        progressMessage = L("扫描完成", "Scan complete")
        let hasRemoteDevices = result.devices.contains { !$0.isLocal }
        if hasRemoteDevices {
            // A remote device proves local network access is working.
            localNetworkStatus = .authorized
            rescanAfterLocalNetworkGrant = false
        } else if localNetworkStatus != .authorized {
            // The scan may have overlapped the permission prompt. If access is granted later,
            // refresh automatically instead of leaving an empty result behind.
            rescanAfterLocalNetworkGrant = true
            ensureLocalNetworkMonitor()
        } else if rescanAfterLocalNetworkGrant {
            // Access was granted while this scan was running; give it one clean pass.
            rescanAfterLocalNetworkGrant = false
            scheduleRescanAfterGrant()
        }
        if let selectedDeviceID, !devices.contains(where: { $0.ip == selectedDeviceID }) {
            self.selectedDeviceID = nil
            cancelDetailScan()
        }
        if selectedDeviceID == nil,
           let wanted = ProcessInfo.processInfo.environment["RETILIUM_OPEN_DEVICE"],
           devices.contains(where: { $0.ip == wanted }) {
            self.selectedDeviceID = wanted
        }
    }

    private func scheduleRescanAfterGrant() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !self.isScanning, self.selectedInterface?.isSupported == true else { return }
            self.startScan()
        }
    }

    func cancelScan(silent: Bool = false) {
        cancellation?.cancel()
        cancellation = nil
        scanTask?.cancel()
        scanTask = nil
        if isScanning {
            isScanning = false
            if !silent {
                progressMessage = L("已取消扫描", "Scan cancelled")
                progress = 0
            }
        }
    }

    /// Clears the current scan results and selection. Persisted options (local host visibility,
    /// custom names, view mode) are kept so the next scan restores them.
    func clearResults() {
        cancelScan(silent: true)
        cancelDetailScan()
        selectedDeviceID = nil
        devices = []
        lastScan = nil
        progress = 0
        progressMessage = ""
        errorMessage = nil
        rescanAfterLocalNetworkGrant = false
        previousScanKeys = []
        newDeviceKeys = []
        returningDeviceKeys = []
        addedPortsByKey = [:]
        offlineDevices = []
    }

    // MARK: Known-device history

    func isNewDevice(_ device: DiscoveredDevice) -> Bool {
        newDeviceKeys.contains(device.aliasKey)
    }

    func isReturningDevice(_ device: DiscoveredDevice) -> Bool {
        returningDeviceKeys.contains(device.aliasKey)
    }

    func historyRecord(for device: DiscoveredDevice) -> KnownDeviceRecord? {
        historyRecords[device.aliasKey]
    }

    func addedPorts(for device: DiscoveredDevice) -> Set<Int> {
        Set(addedPortsByKey[device.aliasKey] ?? [])
    }

    /// Removes one device from the known-device history (offline list and change markers).
    func forgetDeviceFromHistory(_ key: String) {
        historyRecords = DeviceHistory.forgetting(key, in: historyRecords)
        DeviceHistoryStore.save(historyRecords)
        offlineDevices.removeAll { $0.key == key }
        newDeviceKeys.remove(key)
        returningDeviceKeys.remove(key)
        addedPortsByKey.removeValue(forKey: key)
    }

    /// Clears the entire known-device history while keeping custom names and scan results.
    func clearDeviceHistory() {
        historyRecords = [:]
        DeviceHistoryStore.clear()
        offlineDevices = []
        newDeviceKeys = []
        returningDeviceKeys = []
        addedPortsByKey = [:]
        previousScanKeys = []
    }

    /// Renames a device for display. Empty / whitespace-only names remove the custom alias.
    /// The alias is persisted in `UserDefaults` (`settings.lan.aliases`) and keyed by MAC (or IP).
    func renameDevice(_ ip: String, to rawName: String) {
        guard let device = devices.first(where: { $0.ip == ip }) else { return }
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = device.aliasKey
        if trimmed.isEmpty {
            aliases.removeValue(forKey: key)
        } else {
            aliases[key] = trimmed
        }
        UserDefaults.standard.set(aliases, forKey: Self.aliasesKey)
        devices = visibleDevices(lastScan?.devices ?? devices)
    }

    // MARK: Scan snapshots

    /// Saves the currently visible scan results as a snapshot for later comparison.
    func saveCurrentSnapshot() {
        guard let scan = lastScan, !devices.isEmpty else {
            notifyAction(L("没有可保存的扫描结果", "No scan results to save"))
            return
        }
        let snapshot = ScanSnapshotStore.makeSnapshot(devices: devices, interface: scan.interface)
        do {
            try ScanSnapshotStore.save(snapshot, to: snapshotDirectory)
            snapshots = ScanSnapshotStore.load(from: snapshotDirectory)
            notifyAction(L("已保存扫描快照 · \(snapshot.devices.count) 台设备", "Saved scan snapshot · \(snapshot.devices.count) devices"))
        } catch {
            notifyAction(L("保存快照失败：\(error.localizedDescription)", "Failed to save snapshot: \(error.localizedDescription)"))
        }
    }

    func deleteSnapshot(_ id: UUID) {
        ScanSnapshotStore.delete(id: id, from: snapshotDirectory)
        snapshots = ScanSnapshotStore.load(from: snapshotDirectory)
    }

    // MARK: Quick actions

    /// Shows a short-lived confirmation banner for quick actions.
    func notifyAction(_ message: String) {
        actionNotice = message
        actionNoticeTask?.cancel()
        actionNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            self?.actionNotice = nil
        }
    }

    /// Sends a Wake-on-LAN magic packet to the device's MAC address.
    func wakeOnLAN(_ ip: String) async {
        guard let device = devices.first(where: { $0.ip == ip }) else { return }
        guard let mac = device.macAddress, let packet = WakeOnLAN.magicPacket(forMAC: mac) else {
            notifyAction(L("无法唤醒：未获取到有效的 MAC 地址", "Cannot wake: no valid MAC address available"))
            return
        }
        let targets = WakeOnLAN.broadcastTargets(forIP: device.ip, prefixLength: selectedInterface?.network.prefixLength)
        let sent = await WakeOnLAN.send(magicPacket: packet, to: targets)
        if sent {
            notifyAction(L("已向 \(device.displayName) 发送网络唤醒魔术包", "Sent a Wake-on-LAN magic packet to \(device.displayName)"))
        } else {
            notifyAction(L("网络唤醒发送失败：无法创建 UDP 套接字", "Wake-on-LAN failed: unable to open a UDP socket"))
        }
    }

    // MARK: Device selection and deep port scan

    func selectDevice(_ ip: String?) {
        guard ip != selectedDeviceID else { return }
        cancelDetailScan()
        selectedDeviceID = ip
        detailProgress = 0
        detailMessage = ""
        detailError = nil
        detailResultCount = 0
        detailScannedPortCount = 0
        detailDeviceIP = nil
        detailPreset = .common
        resetFingerprintState()
    }

    func startDetailScan() {
        guard let device = selectedDevice else { return }
        let ports: [Int]
        do {
            ports = try detailPreset.ports(customText: detailCustomText)
        } catch {
            detailError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            detailMessage = ""
            return
        }
        guard let ipValue = IPv4.parse(device.ip), !ports.isEmpty else {
            detailError = L("设备 IP 地址无效", "Invalid device IP address")
            return
        }
        cancelDetailScan()
        detailError = nil
        detailIsScanning = true
        detailProgress = 0
        detailMessage = L("正在扫描 \(ports.count) 个 TCP 端口…", "Scanning \(ports.count) TCP ports…")
        detailDeviceIP = device.ip
        detailResultCount = 0
        detailScannedPortCount = 0
        let token = ScanCancellation()
        detailCancellation = token
        let ip = device.ip
        let targets = ports.map { PortTarget(ip: ip, ipValue: ipValue, port: $0) }
        let timeout = profile.connectTimeout
        let started = Date()

        detailTask = Task { [weak self] in
            let results = await PortScanner.scan(
                targets: targets,
                timeout: timeout,
                concurrency: 448,
                cancellation: token,
                progress: { [weak self] done, total in
                    Task { @MainActor [weak self] in
                        self?.updateDetailProgress(done: done, total: total, token: token)
                    }
                }
            )
            guard !Task.isCancelled, let self, self.detailCancellation === token else { return }
            self.finishDetailScan(ip: ip, results: results, scannedPorts: ports.count, started: started)
        }
    }

    private func updateDetailProgress(done: Int, total: Int, token: ScanCancellation) {
        guard detailCancellation === token, detailIsScanning, detailDeviceIP == selectedDeviceID else { return }
        detailProgress = total > 0 ? Double(done) / Double(total) : 0
        detailScannedPortCount = done
        detailMessage = L("正在扫描 TCP 端口 · \(done)/\(total)", "Scanning TCP ports · \(done)/\(total)")
    }

    private func finishDetailScan(ip: String, results: [OpenPortResult], scannedPorts: Int, started: Date) {
        detailCancellation = nil
        detailTask = nil
        detailIsScanning = false
        detailProgress = 1
        detailScannedPortCount = scannedPorts
        detailResultCount = results.count
        detailMessage = L("扫描完成 · 发现 \(results.count) 个开放端口 · 用时 \(DurationFormatter.short(Date().timeIntervalSince(started)))", "Scan complete · \(results.count) open ports found · took \(DurationFormatter.short(Date().timeIntervalSince(started)))")

        var full = lastScan?.devices ?? devices
        guard let index = full.firstIndex(where: { $0.ip == ip }) else { return }
        var portMap: [Int: OpenPort] = [:]
        for existing in full[index].openPorts { portMap[existing.port] = existing }
        for result in results { portMap[result.port] = result.asOpenPort }
        full[index].openPorts = portMap.values.sorted { $0.port < $1.port }
        if !results.isEmpty { full[index].discoveryMethods.insert(.tcp) }
        full[index].lastSeen = Date()
        if let scan = lastScan {
            // Keep the summary's full device list in sync when the user closes and reopens the inspector.
            lastScan = LANScanResult(
                devices: full, duration: scan.duration, totalHosts: scan.totalHosts,
                arpDeviceCount: scan.arpDeviceCount, bonjourRecordCount: scan.bonjourRecordCount,
                scannedAt: scan.scannedAt, interface: scan.interface
            )
        }
        devices = visibleDevices(full)
    }

    // MARK: Service fingerprints

    private func resetFingerprintState() {
        fingerprintCancellation?.cancel()
        fingerprintCancellation = nil
        fingerprintTask?.cancel()
        fingerprintTask = nil
        fingerprintIsScanning = false
        fingerprintMessage = ""
        fingerprintDeviceIP = nil
        fingerprintError = nil
    }

    /// Probes every open port of the selected device for banners, HTTP responses and TLS
    /// certificate details. Results are stored on the device (`fingerprints`).
    func startFingerprintScan() {
        guard let device = selectedDevice else { return }
        let ports = device.sortedPorts.map(\.port)
        guard !ports.isEmpty else {
            fingerprintDeviceIP = device.ip
            fingerprintError = L("没有可供识别的开放端口，请先完成端口扫描。", "No open ports to fingerprint. Run a port scan first.")
            return
        }
        resetFingerprintState()
        fingerprintIsScanning = true
        fingerprintDeviceIP = device.ip
        fingerprintMessage = L("正在识别 \(ports.count) 个开放端口的服务指纹…", "Fingerprinting \(ports.count) open ports…")
        let ip = device.ip
        let token = ScanCancellation()
        fingerprintCancellation = token
        fingerprintTask = Task { [weak self] in
            let results = await ServiceFingerprintService.scan(ip: ip, ports: ports)
            guard !Task.isCancelled, let self, self.fingerprintCancellation === token else { return }
            self.finishFingerprintScan(ip: ip, results: results)
        }
    }

    private func finishFingerprintScan(ip: String, results: [ServiceFingerprint]) {
        fingerprintCancellation = nil
        fingerprintTask = nil
        fingerprintIsScanning = false
        var full = lastScan?.devices ?? devices
        guard let index = full.firstIndex(where: { $0.ip == ip }) else { return }
        full[index].fingerprints = results
        if let scan = lastScan {
            lastScan = LANScanResult(
                devices: full, duration: scan.duration, totalHosts: scan.totalHosts,
                arpDeviceCount: scan.arpDeviceCount, bonjourRecordCount: scan.bonjourRecordCount,
                scannedAt: scan.scannedAt, interface: scan.interface
            )
        }
        devices = visibleDevices(full)
        if results.isEmpty {
            fingerprintMessage = ""
            fingerprintError = L("未能获取到可识别的服务指纹：部分协议不会主动发送横幅，或端口需要认证后才响应。", "No recognizable fingerprints were returned: some protocols send no banner, or the port responds only after authentication.")
        } else {
            fingerprintError = nil
            fingerprintMessage = L("识别完成 · 获取 \(results.count) 个服务指纹", "Complete · \(results.count) fingerprints gathered")
        }
    }

    func cancelFingerprintScan() {
        fingerprintCancellation?.cancel()
        fingerprintCancellation = nil
        fingerprintTask?.cancel()
        fingerprintTask = nil
        if fingerprintIsScanning {
            fingerprintIsScanning = false
            fingerprintMessage = L("已取消服务指纹识别", "Fingerprint scan cancelled")
        }
    }

    func cancelDetailScan() {
        detailCancellation?.cancel()
        detailCancellation = nil
        detailTask?.cancel()
        detailTask = nil
        if detailIsScanning {
            detailIsScanning = false
            detailMessage = L("已取消端口扫描", "Port scan cancelled")
        }
    }
}
