import AppIntents
import Foundation

/// Runs a quick LAN scan from Shortcuts / Spotlight without opening the main window.
struct ScanLANIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan Local Network"
    static let description = IntentDescription("Scan the current LAN and report how many hosts were found, along with device names and open ports.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = await QuickActionsService.scanLAN(profile: .quick)
        return .result(dialog: IntentDialog(stringLiteral: summary.scanDialogText))
    }
}

/// Reports the current local IP, default gateway and Wi-Fi state from Shortcuts / Spotlight.
struct GetNetworkStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Network Status"
    static let description = IntentDescription("Read the local IP address, default gateway and current Wi-Fi status.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = await QuickActionsService.networkStatus()
        return .result(dialog: IntentDialog(stringLiteral: summary.statusDialogText))
    }
}

/// Exposes the intents to the Shortcuts app and Spotlight.
struct RetiliumShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ScanLANIntent(),
            phrases: [
                "Scan my network with \(.applicationName)",
                "用 \(.applicationName) 扫描局域网"
            ],
            shortTitle: "Scan LAN",
            systemImageName: "point.3.connected.trianglepath.dotted"
        )
        AppShortcut(
            intent: GetNetworkStatusIntent(),
            phrases: [
                "Check my network with \(.applicationName)",
                "用 \(.applicationName) 查看网络状态"
            ],
            shortTitle: "Network Status",
            systemImageName: "network"
        )
    }
}
