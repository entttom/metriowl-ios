import Foundation

/// The bundle that holds the app's string catalog (`Localizable.xcstrings`, English and German).
///
/// The app, the widgets and the notification extension all read their texts from here, so the language the person
/// chose for the app in the system settings applies everywhere. Other system languages fall back to English.
public enum Strings {
    public static let bundle: Bundle = .module

    /// For tests that draw a view in both languages: "de" or "en" in place of the language of the app.
    @TaskLocal public static var language: String?

    static func table() -> Bundle {
        guard let language, let path = bundle.path(forResource: language, ofType: "lproj") else { return bundle }
        return Bundle(path: path) ?? bundle
    }
}

/// The localized text for a fixed key. Keys are the English text.
public func L(_ key: String) -> String {
    Strings.table().localizedString(forKey: key, value: nil, table: nil)
}

/// The localized text for a format key such as `"%lld open reviews"`, with plural rules from the catalog.
public func L(_ key: String, _ arguments: any CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: arguments)
}
