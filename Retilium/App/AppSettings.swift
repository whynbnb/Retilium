import Foundation
import SwiftUI
import AppKit
import Observation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    var resolvesToChinese: Bool {
        switch self {
        case .chinese: true
        case .english: false
        case .system: L10n.systemPrefersChinese
        }
    }

    var title: String {
        switch self {
        case .system: L("跟随系统", "System")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("跟随系统", "System")
        case .light: L("浅色", "Light")
        case .dark: L("深色", "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// User preferences persisted in `UserDefaults` and applied app-wide.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            defaults.set(language.rawValue, forKey: Keys.language)
            L10n.apply(language)
        }
    }

    var theme: AppTheme {
        didSet {
            guard theme != oldValue else { return }
            defaults.set(theme.rawValue, forKey: Keys.theme)
            AppSettings.applyAppearance(theme)
        }
    }

    /// Environment variable inspected for the user-provided iperf3 binary (default `IPERF3`).
    var iperf3EnvironmentVariable: String {
        didSet {
            guard iperf3EnvironmentVariable != oldValue else { return }
            defaults.set(iperf3EnvironmentVariable, forKey: Keys.iperf3EnvironmentVariable)
        }
    }

    /// Optional explicit path to the iperf3 executable; takes precedence over the environment variable.
    var iperf3CustomPath: String {
        didSet {
            guard iperf3CustomPath != oldValue else { return }
            defaults.set(iperf3CustomPath, forKey: Keys.iperf3CustomPath)
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let language = "settings.language"
        static let theme = "settings.theme"
        static let iperf3EnvironmentVariable = "settings.iperf3.environmentVariable"
        static let iperf3CustomPath = "settings.iperf3.customPath"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedLanguage = defaults.string(forKey: Keys.language) ?? AppLanguage.system.rawValue
        let storedTheme = defaults.string(forKey: Keys.theme) ?? AppTheme.system.rawValue
        language = AppLanguage(rawValue: storedLanguage) ?? .system
        theme = AppTheme(rawValue: storedTheme) ?? .system
        if let storedEnvironmentVariable = defaults.string(forKey: Keys.iperf3EnvironmentVariable),
           !storedEnvironmentVariable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            iperf3EnvironmentVariable = storedEnvironmentVariable
        } else {
            iperf3EnvironmentVariable = Iperf3BinaryResolver.defaultEnvironmentVariable
        }
        iperf3CustomPath = defaults.string(forKey: Keys.iperf3CustomPath) ?? ""
        L10n.apply(language)
        AppSettings.applyAppearance(theme)
    }

    static func applyAppearance(_ theme: AppTheme) {
        let app = NSApplication.shared
        switch theme {
        case .system: app.appearance = nil
        case .light: app.appearance = NSAppearance(named: .aqua)
        case .dark: app.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
