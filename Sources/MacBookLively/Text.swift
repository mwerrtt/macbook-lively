import Foundation

private let turkish = Locale.preferredLanguages.first?.hasPrefix("tr") == true

/// English and Turkish side by side, picked from the system language.
func L(_ english: String, _ turkishText: String) -> String { turkish ? turkishText : english }

struct UserMessage: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
