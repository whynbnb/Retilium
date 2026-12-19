import SwiftUI
import AppKit
import QuickLook

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openSettings) private var openSettings
    @State private var selection: AppSection? = RootView.initialSection
    @State private var systemModel = SystemInfoViewModel()
    @State private var lanModel = LANScannerViewModel()
    @State private var portsModel = LocalPortsViewModel()
    @State private var wifiModel = WiFiViewModel()
    @State private var bluetoothModel = BluetoothScanner()
    @State private var throughput = NetworkThroughputMonitor()
    @State private var toolsModel = NetworkToolsViewModel()
    @State private var iperf3Model = Iperf3ViewModel()
    @State private var reportURL: URL?
    @State private var reportError: String?

    /// Optional development hook: `RETILIUM_SECTION=lan` opens a specific section for UI automation.
    private static var initialSection: AppSection? {
        if let raw = ProcessInfo.processInfo.environment["RETILIUM_SECTION"],
           let section = AppSection(rawValue: raw) {
            return section
        }
        return .dashboard
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 214, ideal: 228, max: 264)
        } detail: {
            ZStack {
                AppBackground()
                detailContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .environment(systemModel)
        .environment(lanModel)
        .environment(portsModel)
        .environment(wifiModel)
        .environment(bluetoothModel)
        .environment(throughput)
        .environment(toolsModel)
        .environment(iperf3Model)
        // Rebuild the view tree (not the models) when the UI language changes so every
        // `L(...)` call re-evaluates with the new language.
        .id(settings.language)
        .quickLookPreview($reportURL)
        .alert(L("无法生成报告", "Unable to Generate Report"), isPresented: Binding(
            get: { reportError != nil },
            set: { if !$0 { reportError = nil } }
        )) {
            Button(L("好", "OK"), role: .cancel) {}
        } message: {
            Text(reportError ?? "")
        }
        .task {
            await bootstrap()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Returning from System Settings (or any app switch) is the moment a permission
            // decision may have changed; resync every permission-backed model instead of
            // trusting the state captured when a scan first started.
            wifiModel.refreshPermissionStatus()
            bluetoothModel.refreshFromSystem()
            lanModel.refreshLocalNetworkPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestReportPreview)) { _ in
            presentReport()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestSystemReload)) { _ in
            Task { await systemModel.reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenSettings)) { _ in
            openSettings()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selection ?? .dashboard {
        case .dashboard:
            DashboardView(selection: $selection) {
                presentReport()
            }
        case .lan:
            LANScannerView()
        case .ports:
            LocalPortsView()
        case .wifi:
            WiFiView()
        case .bluetooth:
            BluetoothView()
        case .tools:
            NetworkToolsView()
        case .system:
            SystemInfoView()
        }
    }

    /// Kicks off all independent data sources at launch so the dashboard is populated immediately.
    private func bootstrap() async {
        Task { await portsModel.loadIfNeeded() }
        wifiModel.refreshPermissionStatus()
        Task { await wifiModel.refreshCurrent() }
        bluetoothModel.refreshFromSystem()
        Task { await lanModel.onAppear() }
        await systemModel.loadIfNeeded()
        // Development hooks used for UI automation/screenshots; inert in normal launches.
        if ProcessInfo.processInfo.environment["RETILIUM_SHOW_REPORT"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                presentReport()
            }
        }
        if ProcessInfo.processInfo.environment["RETILIUM_OPEN_SETTINGS"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                NotificationCenter.default.post(name: .requestOpenSettings, object: nil)
            }
        }
        if ProcessInfo.processInfo.environment["RETILIUM_OPEN_ABOUT"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                AboutWindowController.shared.show()
            }
        }
        if let raw = ProcessInfo.processInfo.environment["RETILIUM_SET_LANGUAGE"], let language = AppLanguage(rawValue: raw) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1200))
                settings.language = language
            }
        }
        if let raw = ProcessInfo.processInfo.environment["RETILIUM_SET_THEME"], let theme = AppTheme(rawValue: raw) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1200))
                settings.theme = theme
            }
        }
    }

    @MainActor
    private func presentReport() {
        let input = ReportInput(
            system: systemModel.snapshot,
            lanInterfaceTitle: lanModel.lastScan?.interface.title,
            lanSubnet: lanModel.lastScan?.interface.network.cidr,
            lanDevices: lanModel.devices,
            lanScannedAt: lanModel.lastScan?.scannedAt,
            lanDuration: lanModel.lastScan?.duration,
            localPorts: portsModel.entries,
            portsPrivileged: portsModel.isPrivileged,
            portsScannedAt: portsModel.lastUpdated,
            wifiCurrent: wifiModel.current,
            wifiNetworks: wifiModel.nearby,
            wifiScannedAt: wifiModel.nearbyScannedAt,
            bleDevices: bluetoothModel.devices,
            generatedAt: Date()
        )
        do {
            let url = try ReportBuilder.write(input)
            reportURL = nil
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(90))
                reportURL = url
            }
        } catch {
            reportError = error.localizedDescription
        }
    }
}
