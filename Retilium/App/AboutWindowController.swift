import AppKit
import SwiftUI

/// Presents the single custom About window from the app menu.
@MainActor
final class AboutWindowController: NSWindowController {
    static let shared = AboutWindowController()

    private static let contentWidth: CGFloat = 400
    private var hasCentered = false

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        super.init(window: window)

        let hosting = NSHostingController(rootView: AboutView().environment(AppSettings.shared))
        hosting.sizingOptions = [.preferredContentSize]
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: Self.contentWidth, height: hosting.view.fittingSize.height))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        guard let window else { return }
        window.title = L("关于 Retilium", "About Retilium")
        if !hasCentered {
            window.center()
            hasCentered = true
        }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
