import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, english, turkish
    var id: String { rawValue }

    private static let key = "appLanguage"
    /// Read once at launch: choosing a language below also changes what `preferredLanguages` reports.
    private static let systemIsTurkish: Bool = {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return (global ?? Locale.preferredLanguages).first?.hasPrefix("tr") == true
    }()

    private(set) static var current = UserDefaults.standard.string(forKey: key).flatMap(AppLanguage.init) ?? .system

    static func select(_ language: AppLanguage) {
        current = language
        let defaults = UserDefaults.standard
        defaults.set(language.rawValue, forKey: key)
        // Menus and dialogs that macOS supplies follow this from the next launch.
        switch language {
        case .system: defaults.removeObject(forKey: "AppleLanguages")
        case .english: defaults.set(["en"], forKey: "AppleLanguages")
        case .turkish: defaults.set(["tr"], forKey: "AppleLanguages")
        }
    }

    var isTurkish: Bool { self == .turkish || (self == .system && Self.systemIsTurkish) }
    var locale: Locale { self == .system ? .current : Locale(identifier: isTurkish ? "tr_TR" : "en_US") }

    /// Languages carry their own names, so they can be found from any language.
    var label: String {
        switch self {
        case .system: L("Same as macOS", "macOS ile aynı")
        case .english: "English"
        case .turkish: "Türkçe"
        }
    }
}

/// English and Turkish side by side, picked from the chosen language.
func L(_ english: String, _ turkish: String) -> String { AppLanguage.current.isTurkish ? turkish : english }

struct UserMessage: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
