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

    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let language = "settings.language"
        static let theme = "settings.theme"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedLanguage = defaults.string(forKey: Keys.language) ?? AppLanguage.system.rawValue
        let storedTheme = defaults.string(forKey: Keys.theme) ?? AppTheme.system.rawValue
        language = AppLanguage(rawValue: storedLanguage) ?? .system
        theme = AppTheme(rawValue: storedTheme) ?? .system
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
