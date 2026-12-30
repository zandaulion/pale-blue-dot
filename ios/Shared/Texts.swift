import Foundation

/// A text in the app's language, by the Android app's key. See ios/tools/strings.py.
func L(_ key: String) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    assert(text != key, "No text for \(key)")
    return text
}

/// A text with values in it, their digits as the app's language writes them.
func L(_ key: String, _ values: CVarArg...) -> String {
    String(format: L(key), locale: AppLanguage.locale, arguments: values)
}

enum AppLanguage {
    /// One of the app's 12 languages, chosen by iOS from the person's settings.
    static let tag = Bundle.main.preferredLocalizations.first ?? "en"

    /// The app's language with the person's own region and calendar habits, when they fit together.
    static let locale: Locale = {
        let current = Locale.current
        let language = Locale.Language(identifier: tag)
        return current.language.languageCode == language.languageCode ? current : Locale(identifier: tag)
    }()

    static let isRightToLeft = Locale.Language(identifier: tag).characterDirection == .rightToLeft

    static var name: String {
        let own = Locale(identifier: tag)
        return own.localizedString(forIdentifier: tag)?.localizedCapitalized ?? tag
    }
}
