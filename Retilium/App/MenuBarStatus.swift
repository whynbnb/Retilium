import SwiftUI
import Observation
import AppKit

/// App-wide sampler backing the menu bar extra: live throughput plus a compact network summary.
@MainActor
@Observable
final class MenuBarStatusModel {
    static let shared = MenuBarStatusModel()

    var throughput = NetworkThroughputMonitor()
    var wifi: WiFiCurrent?
    var primaryIP: String?
    var primaryInterfaceName: String?
    var gateway: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var tick = 0

    /// Starts sampling once (idempotent). Throughput is sampled every second, Wi-Fi state every
    /// other second, and static network details once at startup.
    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            await self?.loadNetworkSnapshot()
            await self?.throughput.sample()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                guard let self else { return }
                await self.throughput.sample()
                self.tick += 1
                if self.tick % 2 == 0, let current = await WiFiService.currentAsync(), self.wifi != current {
                    self.wifi = current
                }
            }
        }
    }

    private func loadNetworkSnapshot() async {
        let snapshot = await NetworkInfoService.load()
        primaryIP = snapshot.primaryInterface?.primaryIPv4?.addressString
        primaryInterfaceName = snapshot.primaryInterface?.kindLabel
        gateway = snapshot.defaultGateway
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Starts sampling when the menu bar item is visible and stops it when the user hides it.
    func setMenuBarEnabled(_ enabled: Bool) {
        if enabled {
            start()
        } else {
            stop()
        }
    }
}

/// Fixed-size title shown in the macOS menu bar: live download and upload rates.
/// Rendering as a pre-measured image keeps the status item width stable while numbers change.
struct MenuBarLabel: View {
    let model: MenuBarStatusModel

    var body: some View {
        let style = AppSettings.shared.menuBarStyle
        let download = model.throughput.downloadBytesPerSecond
        let upload = model.throughput.uploadBytesPerSecond
        let colored = MenuBarLabelRenderer.usesColor(download: download, upload: upload, style: style)
        Image(nsImage: MenuBarLabelRenderer.image(download: download, upload: upload, style: style))
            .renderingMode(colored ? .original : .template)
            .accessibilityLabel(Text("↓ \(ByteFormatter.rate(download))  ↑ \(ByteFormatter.rate(upload))"))
    }
}

/// Popover shown when clicking the menu bar item.
struct MenuBarStatusView: View {
    let model: MenuBarStatusModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Retilium")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(L("实时网络状态", "Live network status"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if let name = model.primaryInterfaceName {
                    TagView(text: name, color: .secondary, icon: "network")
                }
            }

            HStack(spacing: 8) {
                rateBlock(
                    title: L("下行", "Download"),
                    value: ByteFormatter.rate(model.throughput.downloadBytesPerSecond),
                    symbol: "arrow.down",
                    tint: Theme.accent
                )
                rateBlock(
                    title: L("上行", "Upload"),
                    value: ByteFormatter.rate(model.throughput.uploadBytesPerSecond),
                    symbol: "arrow.up",
                    tint: Theme.blue
                )
            }

            MenuThroughputChart(samples: model.throughput.history)

            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 6) {
                summaryRow(symbol: "network", label: L("本机 IP", "Local IP"), value: model.primaryIP ?? "—")
                summaryRow(symbol: "arrow.triangle.branch", label: L("默认网关", "Gateway"), value: model.gateway ?? "—")
                summaryRow(symbol: "wifi", label: "Wi-Fi", value: wifiSummary)
            }

            Divider().opacity(0.6)

            HStack(spacing: 8) {
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label(L("打开 Retilium", "Open Retilium"), systemImage: "macwindow")
                }
                .buttonStyle(PrimaryButtonStyle(compact: true))
                Spacer(minLength: 0)
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label(L("退出", "Quit"), systemImage: "power")
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
        .padding(14)
        .frame(width: 292)
    }

    private var wifiSummary: String {
        guard let wifi = model.wifi else { return "—" }
        if !wifi.isPowerOn { return L("已关闭", "Off") }
        guard wifi.isAssociated else { return L("未连接", "Not Connected") }
        if let ssid = wifi.ssid, !ssid.isEmpty {
            return wifi.rssi < 0 ? "\(ssid) · \(wifi.rssi) dBm" : ssid
        }
        if wifi.rssi < 0 { return L("已连接 · \(wifi.rssi) dBm", "Connected · \(wifi.rssi) dBm") }
        return L("已连接", "Connected")
    }

    private func rateBlock(title: String, value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(Circle().fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8))
    }

    private func summaryRow(symbol: String, label: String, value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }
}

/// Minimal dual-series sparkline for the menu bar popover.
private struct MenuThroughputChart: View {
    let samples: [ThroughputSample]
    @Environment(\.colorScheme) private var colorScheme

    private var downColor: Color { colorScheme == .dark ? Theme.accentBright : Theme.accent }
    private var upColor: Color { colorScheme == .dark ? Color(red: 0.50, green: 0.68, blue: 0.98) : Theme.blue }

    var body: some View {
        ZStack {
            if samples.count < 2 {
                Text(L("正在采集流量样本…", "Collecting throughput samples…"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Canvas { context, size in
                    let maximum = max(samples.map(\.downloadBytesPerSecond).max() ?? 0, samples.map(\.uploadBytesPerSecond).max() ?? 0, 1)
                    for (values, color) in [(samples.map(\.downloadBytesPerSecond), downColor), (samples.map(\.uploadBytesPerSecond), upColor)] {
                        var path = Path()
                        for (index, value) in values.enumerated() {
                            let x = CGFloat(index) / CGFloat(max(values.count - 1, 1)) * size.width
                            let normalized = min(max(value / maximum, 0), 1)
                            let y = (size.height - 2) - CGFloat(normalized) * (size.height - 4)
                            if index == 0 {
                                path.move(to: CGPoint(x: x, y: y))
                            } else {
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
        .frame(height: 34)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
    }
}
