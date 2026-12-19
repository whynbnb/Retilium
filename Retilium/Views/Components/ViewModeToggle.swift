import SwiftUI

enum CollectionViewMode: String, CaseIterable, Identifiable {
    case card
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .card: L("卡片模式", "Card View")
        case .list: L("列表模式", "List View")
        }
    }

    var symbolName: String {
        switch self {
        case .card: "square.grid.2x2"
        case .list: "list.bullet"
        }
    }
}

/// Compact card/list segmented toggle shared by the LAN, Ports, Wi-Fi and Bluetooth screens.
struct ViewModeToggle: View {
    @Binding var mode: CollectionViewMode
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CollectionViewMode.allCases) { option in
                let active = mode == option
                Button {
                    mode = option
                } label: {
                    Image(systemName: option.symbolName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(active ? Color.white : Color.secondary)
                        .frame(width: 28, height: 24)
                        .background {
                            if active {
                                Capsule().fill(tint)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
        .fixedSize()
    }
}
