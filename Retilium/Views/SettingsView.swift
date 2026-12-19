import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker(L("主题", "Theme"), selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L("外观", "Appearance"))
            } footer: {
                Text(L(
                    "选择“跟随系统”时，Retilium 会随 macOS 外观自动切换浅色或深色。",
                    "Choose “System” to follow the macOS light or dark appearance automatically."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            Section {
                Picker(L("语言", "Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L("语言", "Language"))
            } footer: {
                Text(L(
                    "选择“跟随系统”时使用 macOS 首选语言；语言更改会立即生效。",
                    "Choose “System” to use the macOS preferred language. Language changes take effect immediately."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle(L("在菜单栏显示实时流量", "Show Live Throughput in Menu Bar"), isOn: $settings.showsMenuBarItem)
                if settings.showsMenuBarItem {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker(L("菜单栏样式", "Menu Bar Style"), selection: $settings.menuBarStyle) {
                            ForEach(MenuBarStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        menuBarPreview
                    }
                }
            } header: {
                Text(L("菜单栏", "Menu Bar"))
            } footer: {
                Text(L(
                    "并排显示与上下叠加使用固定列宽，数值变化时不会让菜单栏项宽度跳动。仅图标样式通过颜色表示数据传输：青色为下载、蓝色为上传，空闲时跟随系统菜单栏颜色。关闭开关即可隐藏菜单栏项；隐藏后关闭主窗口会直接退出 Retilium。",
                    "Side by Side and Stacked use fixed column widths so changing values never make the menu bar item jump in width. Icon Only signals traffic with color: teal for downloads, blue for uploads, and the system menu bar color when idle. Turn the switch off to hide the item; with it hidden, closing the main window quits Retilium."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("环境变量名", "Environment Variable"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("IPERF3", text: $settings.iperf3EnvironmentVariable)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(L("自定义可执行文件路径（优先于环境变量）", "Custom Executable Path (takes precedence)"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField(L("留空则自动探测", "Blank = auto-detect"), text: $settings.iperf3CustomPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))
                        Button(L("选择…", "Choose…")) {
                            chooseIperf3Binary()
                        }
                        if !settings.iperf3CustomPath.isEmpty {
                            Button {
                                settings.iperf3CustomPath = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(L("清除自定义路径", "Clear custom path"))
                        }
                    }
                }

                resolutionStatus
            } header: {
                Text("iperf3")
            } footer: {
                Text(L(
                    "Retilium 不内置也不下载 iperf3，需要你自行安装（如 brew install iperf3）并提供可执行文件。解析顺序：自定义路径 → 环境变量（默认 IPERF3，留空该名称也使用默认值）→ PATH 与常见安装目录（/opt/homebrew/bin、/usr/local/bin、/opt/local/bin、/usr/bin）。图形界面应用只能读取启动时继承的环境变量；如果刚修改 shell 配置，请重新启动 Retilium，或直接填写自定义路径。",
                    "Retilium does not bundle or download iperf3; install it yourself (for example brew install iperf3) and provide the executable. Resolution order: custom path → environment variable (default IPERF3; leaving the name blank also uses the default) → PATH and common install folders (/opt/homebrew/bin, /usr/local/bin, /opt/local/bin, /usr/bin). A GUI app only sees environment variables inherited at launch; after changing your shell configuration, relaunch Retilium or set a custom path."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("设置", "Settings"))
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .id(settings.language)
    }

    private var menuBarPreview: some View {
        let download = 2_400_000.0
        let upload = 320_000.0
        let colored = MenuBarLabelRenderer.usesColor(download: download, upload: upload, style: settings.menuBarStyle)
        return HStack(spacing: 8) {
            Text(L("预览", "Preview"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.19, blue: 0.23))
                Image(nsImage: MenuBarLabelRenderer.image(download: download, upload: upload, style: settings.menuBarStyle))
                    .renderingMode(colored ? .original : .template)
                    .foregroundStyle(.white)
            }
            .frame(width: 170, height: 24)
            Spacer(minLength: 0)
        }
    }

    private var resolution: Iperf3BinaryResolution {
        Iperf3BinaryResolver.resolve(
            customPath: settings.iperf3CustomPath,
            environmentVariable: settings.iperf3EnvironmentVariable
        )
    }

    @ViewBuilder
    private var resolutionStatus: some View {
        let result = resolution
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: result.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(result.isAvailable ? Theme.green : Theme.amber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if let path = result.path {
                    Text(L("当前解析：\(path)", "Resolved: \(path)"))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(result.sourceLabel)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else if let failure = result.localizedFailure {
                    Text(failure)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func chooseIperf3Binary() {
        let panel = NSOpenPanel()
        panel.title = L("选择 iperf3 可执行文件", "Choose the iperf3 Executable")
        panel.prompt = L("选择", "Choose")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.treatsFilePackagesAsDirectories = false
        if FileManager.default.fileExists(atPath: "/opt/homebrew/bin") {
            panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        }
        if panel.runModal() == .OK, let url = panel.url {
            settings.iperf3CustomPath = url.path
        }
    }
}
