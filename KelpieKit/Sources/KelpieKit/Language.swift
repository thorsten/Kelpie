import Foundation

/// The languages of the user interface. The Mac decides and tells the iPad in `hello`.
public enum Language: String, Codable, Sendable, CaseIterable, Equatable {
    case de
    case en

    /// German if the system's first language is German, else English.
    public static var system: Language {
        language(forPreferred: Locale.preferredLanguages)
    }

    static func language(forPreferred preferred: [String]) -> Language {
        preferred.first?.lowercased().hasPrefix("de") == true ? .de : .en
    }

    /// From a stored setting: `"de"`, `"en"`, anything else means "follow the system".
    public init(setting: String?) {
        self = setting.flatMap(Language.init(rawValue:)) ?? .system
    }

    /// The text for this language. Both versions sit side by side at the place of use.
    public func pick(_ german: String, _ english: String) -> String {
        self == .de ? german : english
    }
}
