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

            Section(L("总览", "Overview")) {
                navItem(.dashboard)
            }
            Section(L("网络工具", "Network Tools")) {
                navItem(.lan)
                navItem(.ports)
                navItem(.tools)
            }
            Section(L("无线信号", "Wireless")) {
                navItem(.wifi)
                navItem(.bluetooth)
            }
            Section(L("本机", "This Mac")) {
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
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("Retilium")
                    .font(.display(19, .bold))
                    .tracking(-0.3)
                Text(L("网络信息与安全扫描", "Network Toolkit"))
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
        case .dashboard, .wifi, .tools, .system:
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
                Text(online ? L("网络已连接", "Network Connected") : (system.snapshot == nil ? L("正在读取网络…", "Reading network…") : L("未检测到网络", "No Network Detected")))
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
                Text(L("没有可用的 IPv4 地址", "No IPv4 address available")).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            if let wifiCurrent = wifi.current, wifiCurrent.isPowerOn, wifiCurrent.isAssociated {
                HStack(spacing: 6) {
                    Image(systemName: "wifi")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.blue)
                    Text(wifiCurrent.ssid ?? L("Wi-Fi 已连接", "Wi-Fi Connected"))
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
            HStack(spacing: 6) {
                Text("Retilium \(version)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("设置…（⌘,）", "Settings… (⌘,)"))
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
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
                // Reserve the wider semibold width for every row so switching selection
                // never changes the title width or nudges the trailing badge.
                Text(section.title)
                    .font(.system(size: 13, weight: .semibold))
                    .hidden()
                    .overlay(alignment: .leading) {
                        Text(section.title)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                    }
                Spacer(minLength: 4)
                // Reserve a fixed badge slot so switching between a live dot, a count pill
                // or no badge (e.g. when BLE starts/stops scanning on page changes) never
                // changes the row height or nudges the list.
                badgeView
                    .frame(width: 36, height: 18, alignment: .trailing)
            }
            .frame(height: 18, alignment: .center)
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(isSelected ? 0.09 : (hovering ? 0.05 : 0)))
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
