import Foundation

/// A key with modifiers that works in every app: it opens Kelpie's menu, or toggles
/// the one space it belongs to (SPEC.md 5.6).
public struct KeyShortcut: Codable, Sendable, Equatable {
    public struct Modifiers: OptionSet, Codable, Sendable, Equatable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// The hardware key, as macOS numbers it (a virtual key code).
    public var keyCode: Int
    public var modifiers: Modifiers
    /// How the key is shown: "K", "F5", "↩".
    public var key: String

    public init(keyCode: Int, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// A shortcut that works everywhere must not be a key one types: it needs ⌃, ⌥
    /// or ⌘. Shift alone is not enough.
    public var isUsable: Bool {
        !modifiers.isDisjoint(with: [.control, .option, .command])
    }

    /// Whether both are the same key press, whatever the key is called.
    public func isSameKeys(as other: KeyShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    /// As macOS writes shortcuts: "⌃⌥K".
    public var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + key
    }

    /// The modifiers as Carbon's `RegisterEventHotKey` wants them
    /// (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    public var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= 0x0100 }
        if modifiers.contains(.shift) { flags |= 0x0200 }
        if modifiers.contains(.option) { flags |= 0x0800 }
        if modifiers.contains(.control) { flags |= 0x1000 }
        return flags
    }

    /// Keys that print nothing readable, by key code.
    private static let namedKeys: [Int: String] = [
        36: "↩", 48: "⇥", 49: "␣", 51: "⌫", 117: "⌦",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// What to show for a pressed key: its name if it has one, else the character it
    /// types without modifiers, in upper case. Nil for a key with neither.
    public static func keyLabel(keyCode: Int, characters: String?) -> String? {
        if let name = namedKeys[keyCode] { return name }
        guard let character = characters?.first, !character.isWhitespace,
              character.unicodeScalars.allSatisfy({ $0.value >= 0x20 && !(0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        return String(character).uppercased()
    }

    /// For the settings store: one line of JSON, or nil for a shortcut that is not one.
    public var stored: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? String(decoding: encoder.encode(self), as: UTF8.self)) ?? ""
    }

    public init?(stored: String?) {
        guard let stored, !stored.isEmpty,
              let shortcut = try? JSONDecoder().decode(KeyShortcut.self, from: Data(stored.utf8)),
              shortcut.isUsable
        else { return nil }
        self = shortcut
    }
}
