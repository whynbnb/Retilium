import Foundation

/// Runtime language state for the in-app language preference.
enum L10n {
    /// Whether UI strings should currently be rendered in Chinese. Updated by `AppSettings`
    /// whenever the preference changes and read synchronously by the `L` helper.
    nonisolated(unsafe) private(set) static var isChinese: Bool = systemPrefersChinese

    /// Resolves the macOS preferred language to Chinese or English.
    static var systemPrefersChinese: Bool {
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.lowercased().hasPrefix("zh")
    }

    static func apply(_ language: AppLanguage) {
        isChinese = language.resolvesToChinese
    }
}

/// Returns the variant of a string pair that matches the current UI language.
func L(_ zh: String, _ en: String) -> String {
    L10n.isChinese ? zh : en
}
