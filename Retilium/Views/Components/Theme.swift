import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(red: 0.06, green: 0.66, blue: 0.62)
    static let accentBright = Color(red: 0.36, green: 0.90, blue: 0.84)
    static let blue = Color(red: 0.23, green: 0.47, blue: 0.90)
    static let indigo = Color(red: 0.38, green: 0.38, blue: 0.95)
    static let violet = Color(red: 0.55, green: 0.42, blue: 0.92)
    static let amber = Color(red: 0.94, green: 0.62, blue: 0.20)
    static let rose = Color(red: 0.92, green: 0.34, blue: 0.44)
    static let green = Color(red: 0.20, green: 0.74, blue: 0.46)

    static func signalColor(forRSSI rssi: Int) -> Color {
        switch rssi {
        case (-58)...: green
        case (-68)...: accent
        case (-78)...: amber
        default: rose
        }
    }
}

extension Font {
    /// System font used for titles and large numeric readouts.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - Background

struct AppBackground: View {
    var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .ignoresSafeArea()
    }
}

// MARK: - Surfaces

/// Flat, opaque card surface with a hairline border.
/// Deliberately avoids backdrop materials and drop shadows so scrolling stays smooth.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 18
    var radius: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
            }
    }
}

/// Semantic palette for content rendered inside a `HeroCard`. Hero cards keep their deep
/// slate surface in dark appearance and switch to a calm, light mint-tinted panel in light
/// appearance so they no longer read as a black block on a light page.
struct HeroPalette {
    let isDark: Bool

    private static let lightInk = Color(red: 0.07, green: 0.11, blue: 0.13)
    private static let lightTint = Color(red: 0.06, green: 0.50, blue: 0.47)

    var background: Color {
        isDark ? Color(red: 0.11, green: 0.12, blue: 0.14) : Color(red: 0.918, green: 0.953, blue: 0.949)
    }
    var border: Color {
        isDark ? Color.white.opacity(0.08) : Self.lightTint.opacity(0.22)
    }
    var primaryText: Color { isDark ? .white : Self.lightInk }
    var secondaryText: Color { isDark ? Color.white.opacity(0.68) : Self.lightInk.opacity(0.66) }
    var tertiaryText: Color { isDark ? Color.white.opacity(0.52) : Self.lightInk.opacity(0.54) }
    var faintText: Color { isDark ? Color.white.opacity(0.46) : Self.lightInk.opacity(0.46) }
    var accent: Color { isDark ? Theme.accentBright : Self.lightTint }
    var insetFill: Color { isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.74) }
    var insetStroke: Color { isDark ? Color.white.opacity(0.12) : Self.lightTint.opacity(0.16) }
    var softFill: Color { isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.58) }
    var track: Color { isDark ? Color.white.opacity(0.14) : Self.lightTint.opacity(0.16) }
    var divider: Color { isDark ? Color.white.opacity(0.12) : Self.lightInk.opacity(0.11) }
    var tagColor: Color { isDark ? .white : Self.lightInk.opacity(0.74) }
}

private struct HeroPaletteKey: EnvironmentKey {
    static let defaultValue = HeroPalette(isDark: true)
}

extension EnvironmentValues {
    var heroPalette: HeroPalette {
        get { self[HeroPaletteKey.self] }
        set { self[HeroPaletteKey.self] = newValue }
    }
}

/// Quiet, solid panel used for the primary status readout on each page.
/// It adapts to the appearance: deep slate in dark mode, soft mint-tinted light surface in light mode.
struct HeroCard<Content: View>: View {
    var padding: CGFloat = 22
    var radius: CGFloat = 14
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = HeroPalette(isDark: colorScheme == .dark)
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.background)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1)
            }
            .environment(\.heroPalette, palette)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 13 : 16)
            .padding(.vertical, compact ? 7 : 9)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.78 : 1))
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 7 : 8.5)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.055))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct HeroButtonStyle: ButtonStyle {
    var tint: Color = .white
    var filled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        HeroButtonBody(configuration: configuration, filled: filled)
    }

    private struct HeroButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let filled: Bool
        @Environment(\.heroPalette) private var palette

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(background)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(stroke, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }

        private var foreground: Color {
            if filled {
                return palette.isDark ? Color(red: 0.07, green: 0.16, blue: 0.19) : .white
            }
            return palette.isDark ? .white : palette.primaryText
        }

        private var background: Color {
            if filled {
                return palette.isDark
                    ? Color.white.opacity(configuration.isPressed ? 0.78 : 0.94)
                    : Theme.accent.opacity(configuration.isPressed ? 0.80 : 1)
            }
            return palette.isDark
                ? Color.white.opacity(configuration.isPressed ? 0.22 : 0.12)
                : Theme.accent.opacity(configuration.isPressed ? 0.20 : 0.12)
        }

        private var stroke: Color {
            if palette.isDark {
                return Color.white.opacity(filled ? 0 : 0.20)
            }
            return filled ? Color.clear : Theme.accent.opacity(0.30)
        }
    }
}

struct PlainIconButtonStyle: ButtonStyle {
    var tint: Color = .secondary
    var size: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background {
                Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.055))
            }
            .contentShape(Circle())
    }
}

// MARK: - Small building blocks

struct TagView: View {
    let text: String
    var color: Color = Theme.accent
    var icon: String? = nil
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            }
            Text(text).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(filled ? Color.white : color)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background {
            Capsule().fill(filled ? color : color.opacity(0.12))
        }
        .fixedSize()
    }
}

struct StatusDot: View {
    var color: Color = Theme.green
    var pulsing: Bool = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .frame(width: 12, height: 12)
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    var symbol: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(title).font(.display(24, .bold))
                }
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var mono: Bool = false
    var valueColor: Color = .primary
    var copyable: Bool = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(width: 104, alignment: .leading)
            Text(value)
                .font(mono ? .system(size: 12.5, weight: .medium, design: .monospaced) : .system(size: 12.5, weight: .medium))
                .foregroundStyle(valueColor)
                .textSelection(.enabled)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if copyable {
                Button {
                    copyToPasteboard(value)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.2)); copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(copied ? Theme.accent : Color.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("复制\(label)", "Copy \(label)"))
            }
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 11) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.10)).frame(width: 56, height: 56)
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
    }
}

struct ErrorBanner: View {
    let message: String
    var onDismiss: (() -> Void)? = nil
    var tint: Color = Theme.rose

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(tint)
            Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let onDismiss {
                Button { onDismiss() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.20), lineWidth: 1))
    }
}

struct IconBubble: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(tint.opacity(0.12))
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

struct LoadingPlaceholder: View {
    var height: CGFloat = 80

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .frame(height: height)
    }
}

struct ProgressPill: View {
    let progress: Double
    var tint: Color = Theme.accent
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, proxy.size.width * min(max(progress, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

// MARK: - Clipboard & system helpers

@MainActor
func copyToPasteboard(_ text: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
}

@MainActor
func openLocationPrivacySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
        NSWorkspace.shared.open(url)
    }
}

@MainActor
func openLocalNetworkPrivacySettings() {
    let candidates = [
        "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork",
        "x-apple.systempreferences:com.apple.preference.security?Privacy"
    ]
    for candidate in candidates {
        if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
    }
}

@MainActor
func openBluetoothPrivacySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
        NSWorkspace.shared.open(url)
    }
}

@MainActor
func openBluetoothSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Bluetooth-Settings.extension") {
        NSWorkspace.shared.open(url)
    }
}

@MainActor
func openWiFiSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") {
        NSWorkspace.shared.open(url)
    } else if let fallback = URL(string: "x-apple.systempreferences:com.apple.preference.network") {
        NSWorkspace.shared.open(fallback)
    }
}

@MainActor
func openNetworkSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.network") {
        NSWorkspace.shared.open(url)
    }
}

extension View {
    /// Kept for call-site compatibility; intentionally a no-op so hover does not rescale
    /// cards (rescaling forces re-rasterization and made scrolling feel janky).
    func hoverScale(_ isHovering: Bool, amount: CGFloat = 1.012) -> some View {
        self
    }

    /// Pins a screen to the exact size proposed by its container so a tall fixed panel or grid
    /// can never push the enclosing split view taller than the visible window (which would
    /// otherwise shift the sidebar footer below the window edge).
    func pinnedToAvailableSize() -> some View {
        GeometryReader { proxy in
            self
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

/// Minimal wrapping layout for tag clouds (TXT records, discovery methods, services).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        let width = maxWidth.isFinite ? min(maxWidth, max(widest, 1)) : widest
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
