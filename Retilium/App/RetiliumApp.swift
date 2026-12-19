import SwiftUI
import AppKit

@main
struct RetiliumApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = AppSettings.shared
    @State private var menuStatus = MenuBarStatusModel.shared

    init() {
        ResourceLimits.raiseOpenFileLimit()
    }

    var body: some Scene {
        let _ = settings.language
        WindowGroup(id: "main") {
            RootView()
                .frame(minWidth: 1080, minHeight: 700)
                .environment(settings)
        }
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button(L("设置…", "Settings…")) {
                    NotificationCenter.default.post(name: .requestOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            CommandMenu(L("网络", "Network")) {
                Button(L("快速查看网络报告", "Quick Look Network Report")) {
                    NotificationCenter.default.post(name: .requestReportPreview, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Button(L("刷新系统信息", "Refresh System Information")) {
                    NotificationCenter.default.post(name: .requestSystemReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environment(settings)
        }

        MenuBarExtra {
            MenuBarStatusView(model: menuStatus)
        } label: {
            MenuBarLabel(model: menuStatus)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        AppSettings.applyAppearance(AppSettings.shared.theme)
        Task { @MainActor in
            MenuBarStatusModel.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Never leave a user-started iperf3 client/server running after Retilium quits.
        Iperf3ProcessRegistry.shared.terminateAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar so live throughput stays visible and the main window
        // can be reopened from the menu bar item. Quit is available from the item.
        false
    }
}

extension Notification.Name {
    static let requestReportPreview = Notification.Name("me.whynbnb.retilium.requestReportPreview")
    static let requestSystemReload = Notification.Name("me.whynbnb.retilium.requestSystemReload")
    static let requestOpenSettings = Notification.Name("me.whynbnb.retilium.requestOpenSettings")
}
