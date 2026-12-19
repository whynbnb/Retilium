import SwiftUI
import AppKit

/// Shared chrome for the floating right-hand details sidebar used on the LAN, Ports,
/// Wi-Fi and Bluetooth screens. It slides over the trailing edge of the page without
/// resizing the underlying content, and uses a short animation so it feels immediate.
extension View {
    func inspectorSidebar<Inspector: View>(
        isPresented: Bool,
        width: CGFloat = 396,
        onDismiss: @escaping () -> Void,
        @ViewBuilder inspector: () -> Inspector
    ) -> some View {
        ZStack(alignment: .trailing) {
            self
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // Clicking blank space outside the floating sidebar dismisses it. Child
                // buttons, rows and cards keep precedence, so selecting another item still works.
                .dismissOnTap(enabled: isPresented, action: onDismiss)

            if isPresented {
                inspector()
                    .padding(.vertical, 8)
                    .padding(.trailing, 8)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .compositingGroup()
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
            }
        }
        .clipped()
        .pinnedToAvailableSize()
    }

    /// Adds the native toolbar sidebar toggle button (standard circular liquid-glass look).
    func detailsSidebarToolbar(isPresented: Bool, action: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: action) {
                    Image(systemName: "sidebar.right")
                }
                .help(isPresented ? L("隐藏详情侧边栏", "Hide the details sidebar") : L("展开详情侧边栏", "Show the details sidebar"))
                .accessibilityLabel(L("详情", "Details"))
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func dismissOnTap(enabled: Bool, action: @escaping () -> Void) -> some View {
        if enabled {
            contentShape(Rectangle())
                .onTapGesture(perform: action)
        } else {
            self
        }
    }
}

/// Floating rounded panel that hosts inspector content.
struct InspectorSidebarPanel<Content: View>: View {
    @ViewBuilder var content: Content

    private let cornerRadius: CGFloat = 14

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            }
    }
}

/// Empty placeholder shown when the details sidebar is opened without a selection.
struct InspectorEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = Theme.accent

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            ZStack {
                Circle().fill(tint.opacity(0.10)).frame(width: 54, height: 54)
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Four-column compact facts row used at the top of inspector sidebars.
struct InspectorFactsRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) {
            content
        }
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
    }
}

struct InspectorFact: View {
    let value: String
    var unit: String = ""
    let label: String
    var color: Color = .primary

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.display(16, .bold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct InspectorFactDivider: View {
    var body: some View {
        Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1, height: 26)
    }
}
