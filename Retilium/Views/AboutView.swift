import SwiftUI
import AppKit

/// Static app metadata shown in the About window and shared with docs/tests.
enum AppInfo {
    static let repositoryURL = URL(string: "https://github.com/whynbnb/Retilium")!
    static let licenseURL = URL(string: "https://github.com/whynbnb/Retilium/blob/main/LICENSE")!
    static let repositoryDisplay = "github.com/whynbnb/Retilium"
    static let licenseName = "MIT License"
    static let copyright = "© 2026 0x574859"

    /// Marketing version, kept to two components (e.g. "1.0").
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

struct AboutView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let _ = settings.language
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 112, height: 112)
                .accessibilityLabel("Retilium")
                .padding(.top, 18)

            Text("Retilium")
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 6)

            Text(L("原生 macOS 网络工具箱", "Native macOS Network Toolkit"))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("v\(AppInfo.version)")
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Theme.accent.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.22), lineWidth: 0.8))
                .padding(.top, 10)
                .textSelection(.enabled)
                .accessibilityLabel(L("版本 v\(AppInfo.version)", "Version v\(AppInfo.version)"))

            Text(L(
                "本地优先的 Apple 芯片原生网络工具包：局域网发现、端口与进程、Wi‑Fi 与蓝牙信号、系统信息、网络诊断以及 iperf3 吞吐测试。所有数据只留在本机。",
                "A local-first, Apple-silicon native network toolkit: LAN discovery, ports and processes, Wi‑Fi and Bluetooth signals, system information, diagnostics and iperf3 throughput tests. Everything stays on your Mac."
            ))
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)
            .padding(.horizontal, 2)

            GlassCard(padding: 0, radius: 12) {
                VStack(spacing: 0) {
                    linkRow(
                        symbol: "chevron.left.forwardslash.chevron.right",
                        tint: Theme.blue,
                        title: L("源代码仓库", "Source Repository"),
                        value: AppInfo.repositoryDisplay,
                        help: L("在浏览器中打开 GitHub 仓库", "Open the GitHub repository in your browser")
                    ) {
                        NSWorkspace.shared.open(AppInfo.repositoryURL)
                    }
                    Divider().opacity(0.6).padding(.leading, 46)
                    linkRow(
                        symbol: "checkmark.seal.fill",
                        tint: Theme.green,
                        title: L("开源许可", "Open Source License"),
                        value: AppInfo.licenseName,
                        help: L("在浏览器中查看 MIT 许可证", "View the MIT License in your browser")
                    ) {
                        NSWorkspace.shared.open(AppInfo.licenseURL)
                    }
                }
            }
            .padding(.top, 16)

            VStack(spacing: 3) {
                Text(AppInfo.copyright)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(L("本地优先 · 不收集数据 · 无云端调用", "Local-first · No analytics · No cloud calls"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 20)
        .frame(width: 400)
        .background(AppBackground())
        .id(settings.language)
    }

    private func linkRow(
        symbol: String,
        tint: Color,
        title: String,
        value: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                IconBubble(symbol: symbol, tint: tint, size: 27)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("\(title): \(value)")
    }
}
