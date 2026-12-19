import SwiftUI
import QuickLook

struct RootView: View {
    @State private var selection: AppSection? = RootView.initialSection
    @State private var systemModel = SystemInfoViewModel()
    @State private var lanModel = LANScannerViewModel()
    @State private var portsModel = LocalPortsViewModel()
    @State private var wifiModel = WiFiViewModel()
    @State private var bluetoothModel = BluetoothScanner()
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
        .quickLookPreview($reportURL)
        .alert("无法生成报告", isPresented: Binding(
            get: { reportError != nil },
            set: { if !$0 { reportError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(reportError ?? "")
        }
        .task {
            await bootstrap()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestReportPreview)) { _ in
            presentReport()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestSystemReload)) { _ in
            Task { await systemModel.reload() }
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
        case .system:
            SystemInfoView()
        }
    }

    /// Kicks off all independent data sources at launch so the dashboard is populated immediately.
    private func bootstrap() async {
        Task { await portsModel.loadIfNeeded() }
        Task { await wifiModel.refreshCurrent() }
        Task { await lanModel.onAppear() }
        await systemModel.loadIfNeeded()
        // Development hooks used for UI automation/screenshots; inert in normal launches.
        if ProcessInfo.processInfo.environment["RETILIUM_SHOW_REPORT"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                presentReport()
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
