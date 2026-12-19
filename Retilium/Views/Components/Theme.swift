import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(red: 0.06, green: 0.72, blue: 0.67)
    static let accentBright = Color(red: 0.32, green: 0.94, blue: 0.87)
    static let blue = Color(red: 0.23, green: 0.47, blue: 0.96)
    static let indigo = Color(red: 0.38, green: 0.38, blue: 0.95)
    static let violet = Color(red: 0.57, green: 0.42, blue: 0.96)
    static let amber = Color(red: 0.98, green: 0.64, blue: 0.20)
    static let rose = Color(red: 0.96, green: 0.34, blue: 0.45)
    static let green = Color(red: 0.20, green: 0.78, blue: 0.48)

    static let accentGradient = LinearGradient(
        colors: [Color(red: 0.04, green: 0.68, blue: 0.63), Color(red: 0.10, green: 0.55, blue: 0.88)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let heroGradient = LinearGradient(
        colors: [
            Color(red: 0.035, green: 0.13, blue: 0.21),
            Color(red: 0.035, green: 0.28, blue: 0.33),
            Color(red: 0.04, green: 0.20, blue: 0.37)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let wifiGradient = LinearGradient(
        colors: [
            Color(red: 0.04, green: 0.16, blue: 0.32),
            Color(red: 0.05, green: 0.36, blue: 0.48),
            Color(red: 0.07, green: 0.42, blue: 0.40)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let bleGradient = LinearGradient(
        colors: [
            Color(red: 0.10, green: 0.11, blue: 0.32),
            Color(red: 0.21, green: 0.18, blue: 0.52),
            Color(red: 0.10, green: 0.34, blue: 0.56)
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static func signalColor(forRSSI rssi: Int) -> Color {
        switch rssi {
        case (-58)...: green
        case (-68)...: accent
        case (-78)...: amber
        default: rose
        }
    }

    static func tintPair(for tint: Color) -> [Color] {
        [tint.opacity(0.95), tint.opacity(0.62)]
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Background

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [Theme.accent.opacity(colorScheme == .dark ? 0.13 : 0.16), .clear],
                center: .topLeading, startRadius: 20, endRadius: 760
            )
            RadialGradient(
                colors: [Theme.blue.opacity(colorScheme == .dark ? 0.11 : 0.10), .clear],
                center: .bottomTrailing, startRadius: 20, endRadius: 680
            )
            RadialGradient(
                colors: [Theme.violet.opacity(colorScheme == .dark ? 0.06 : 0.07), .clear],
                center: .center, startRadius: 40, endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Cards

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 20
    var radius: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.07), radius: 16, x: 0, y: 8)
    }
}

struct HeroCard<Content: View>: View {
    var gradient: LinearGradient = Theme.heroGradient
    var padding: CGFloat = 24
    var radius: CGFloat = 24
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(gradient)
                    // Soft brand glows inside the hero surface.
                    GeometryReader { proxy in
                        Circle()
                            .fill(RadialGradient(colors: [Theme.accentBright.opacity(0.30), .clear], center: .center, startRadius: 0, endRadius: proxy.size.height * 0.8))
                            .frame(width: proxy.size.height * 1.5, height: proxy.size.height * 1.5)
                            .offset(x: proxy.size.width - proxy.size.height * 1.1, y: -proxy.size.height * 0.55)
                        Circle()
                            .fill(RadialGradient(colors: [Theme.blue.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: proxy.size.height * 0.7))
                            .frame(width: proxy.size.height * 1.3, height: proxy.size.height * 1.3)
                            .offset(x: -proxy.size.height * 0.45, y: proxy.size.height * 0.6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.18), radius: 22, x: 0, y: 12)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 13 : 17)
            .padding(.vertical, compact ? 7 : 10)
            .background {
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
            }
            .shadow(color: tint.opacity(0.32), radius: 9, x: 0, y: 4)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 11 : 15)
            .padding(.vertical, compact ? 7 : 9)
            .background {
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.11 : 0.055))
            }
            .overlay {
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct HeroButtonStyle: ButtonStyle {
    var tint: Color = .white
    var filled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(filled ? Color(red: 0.03, green: 0.22, blue: 0.28) : Color.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(filled ? Color.white.opacity(configuration.isPressed ? 0.82 : 0.96) : Color.white.opacity(configuration.isPressed ? 0.20 : 0.12))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(filled ? 0 : 0.22), lineWidth: 1)
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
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
            .overlay { Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8) }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
                Image(systemName: icon).font(.system(size: 9.5, weight: .bold))
            }
            Text(text).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(filled ? Color.white : color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background {
            Capsule().fill(filled ? color : color.opacity(0.13))
        }
        .fixedSize()
    }
}

struct StatusDot: View {
    var color: Color = Theme.green
    var pulsing: Bool = false
    @State private var animate = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle().fill(color.opacity(0.35)).frame(width: 15, height: 15)
                    .scaleEffect(animate ? 1.35 : 0.6).opacity(animate ? 0.15 : 0.75)
                    .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false), value: animate)
            }
            Circle().fill(color).frame(width: 7, height: 7)
        }
        .frame(width: 15, height: 15)
        .onAppear { animate = pulsing }
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    var symbol: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.accentGradient)
                    }
                    Text(title).font(.rounded(27, .bold)).tracking(-0.5)
                }
                Text(subtitle)
                    .font(.system(size: 13))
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
                .lineLimit(3)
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
                .help("复制\(label)")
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
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.10)).frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(Theme.accentGradient)
            }
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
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
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.11)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.22), lineWidth: 1))
    }
}

struct IconBubble: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

struct LoadingPlaceholder: View {
    var height: CGFloat = 80
    @State private var pulse = false

    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.primary.opacity(pulse ? 0.07 : 0.035))
            .frame(height: height)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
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
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.6)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, proxy.size.width * min(max(progress, 0), 1)))
                    .animation(.easeOut(duration: 0.25), value: progress)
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
    /// Adds a hover highlight without changing layout.
    func hoverScale(_ isHovering: Bool, amount: CGFloat = 1.012) -> some View {
        scaleEffect(isHovering ? amount : 1)
            .animation(.easeOut(duration: 0.18), value: isHovering)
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
