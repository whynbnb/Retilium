import SwiftUI
import AppKit

struct SidebarView: View {
    @Binding var selection: AppSection?

    @Environment(LANScannerViewModel.self) private var lan
    @Environment(LocalPortsViewModel.self) private var ports
    @Environment(WiFiViewModel.self) private var wifi
    @Environment(BluetoothScanner.self) private var bluetooth
    @Environment(SystemInfoViewModel.self) private var system

    var body: some View {
        List {
            brandHeader
                .padding(.leading, 6)
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 10))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            Section("总览") {
                navItem(.dashboard)
            }
            Section("网络工具") {
                navItem(.lan)
                navItem(.ports)
            }
            Section("无线信号") {
                navItem(.wifi)
                navItem(.bluetooth)
            }
            Section("本机") {
                navItem(.system)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            statusFooter
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 10)
        }
    }

    // MARK: Brand

    private var brandHeader: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 42, height: 42)
                .shadow(color: Theme.accent.opacity(0.28), radius: 8, x: 0, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("Retilium")
                    .font(.rounded(19, .bold))
                    .tracking(-0.3)
                Text("网络信息与安全扫描")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Navigation

    @ViewBuilder
    private func navItem(_ section: AppSection) -> some View {
        SidebarNavButton(
            section: section,
            isSelected: (selection ?? .dashboard) == section,
            badge: badge(for: section)
        ) {
            selection = section
        }
        .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func badge(for section: AppSection) -> SidebarBadge? {
        switch section {
        case .dashboard, .wifi, .system:
            return nil
        case .lan:
            if lan.isScanning { return .live(Theme.accentBright) }
            if lan.hasAutoScanned { return .count(lan.devices.count) }
            return nil
        case .ports:
            if ports.isScanning { return .live(Theme.accent) }
            if ports.hasScanned { return .count(ports.entries.count) }
            return nil
        case .bluetooth:
            if bluetooth.isScanning { return .live(Theme.violet) }
            if !bluetooth.devices.isEmpty { return .count(bluetooth.devices.count) }
            return nil
        }
    }

    // MARK: Footer

    private var statusFooter: some View {
        let network = system.network
        let active = network?.activeInterfaces ?? []
        let primary = network?.primaryInterface
        let online = !active.isEmpty
        let version = system.snapshot?.software.appVersion ?? "1.0.0"

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                StatusDot(color: online ? Theme.green : Color.secondary.opacity(0.6), pulsing: online)
                Text(online ? "网络已连接" : (system.snapshot == nil ? "正在读取网络…" : "未检测到网络"))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer(minLength: 4)
            }
            if let primary, let ipv4 = primary.primaryIPv4 {
                HStack(spacing: 6) {
                    Image(systemName: "network")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(ipv4.addressString)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text("· \(primary.kindLabel)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if system.snapshot == nil {
                ProgressPill(progress: 0.45, tint: Theme.accent, height: 4)
            } else {
                Text("没有可用的 IPv4 地址").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            if let wifiCurrent = wifi.current, wifiCurrent.isPowerOn, wifiCurrent.isAssociated {
                HStack(spacing: 6) {
                    Image(systemName: "wifi")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.blue)
                    Text(wifiCurrent.ssid ?? "Wi-Fi 已连接")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if wifiCurrent.rssi < 0 {
                        Text("\(wifiCurrent.rssi) dBm")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Divider().opacity(0.5)
            HStack {
                Text("Retilium \(version)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Apple Silicon")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.regularMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        }
    }
}

enum SidebarBadge {
    case count(Int)
    case live(Color)
}

private struct SidebarNavButton: View {
    let section: AppSection
    let isSelected: Bool
    let badge: SidebarBadge?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isSelected ? Theme.accent : Color.secondary)
                    .frame(width: 20)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                badgeView
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected
                          ? AnyShapeStyle(LinearGradient(colors: [Theme.accent.opacity(0.22), Theme.blue.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
                          : AnyShapeStyle(Color.primary.opacity(hovering ? 0.055 : 0)))
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.26), lineWidth: 0.8)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }

    @ViewBuilder
    private var badgeView: some View {
        switch badge {
        case .count(let value):
            Text("\(value)")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        case .live(let tint):
            LiveWaveIndicator(tint: tint)
        case nil:
            EmptyView()
        }
    }
}
