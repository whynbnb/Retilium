import SwiftUI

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
        }
        .formStyle(.grouped)
        .navigationTitle(L("设置", "Settings"))
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .id(settings.language)
    }
}
