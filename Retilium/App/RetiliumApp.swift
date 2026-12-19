import SwiftUI
import AppKit

@main
struct RetiliumApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        ResourceLimits.raiseOpenFileLimit()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 1080, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("网络") {
                Button("快速查看网络报告") {
                    NotificationCenter.default.post(name: .requestReportPreview, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Button("刷新系统信息") {
                    NotificationCenter.default.post(name: .requestSystemReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

extension Notification.Name {
    static let requestReportPreview = Notification.Name("me.whynbnb.retilium.requestReportPreview")
    static let requestSystemReload = Notification.Name("me.whynbnb.retilium.requestSystemReload")
}
