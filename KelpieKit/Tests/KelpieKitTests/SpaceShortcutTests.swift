import Foundation
import Testing
@testable import KelpieKit

@Suite struct SpaceShortcutTests {
    static let k = KeyShortcut(keyCode: 40, modifiers: [.control, .option], key: "K")

    @Test func aShortcutComesFromTheSpacesOwnEntry() throws {
        let json = """
        {
          "defaults": {"shortcut": {"key": "D", "keyCode": 2, "modifiers": 3}},
          "A": {"shortcut": {"key": "K", "keyCode": 40, "modifiers": 3}},
          "B": {"agent": "claude"},
          "C": {"shortcut": {"key": "K", "keyCode": 40, "modifiers": 4}}
        }
        """
        let config = try SpacesConfig(data: Data(json.utf8))
        #expect(config.shortcut(for: "A") == Self.k)
        #expect(config.shortcut(for: "B") == nil)
        // Shift alone is no shortcut, and `defaults` has none to give.
        #expect(config.shortcut(for: "C") == nil)
        #expect(config.shortcut(for: SpacesConfig.defaultsKey) == nil)
        #expect(config.shortcut(for: "Unknown") == nil)
        #expect(config.shortcuts == ["A": Self.k])
    }

    @Test func theSameKeysAreFoundAtAnotherSpace() {
        let config = SpacesConfig(entries: [
            "A": .init(shortcut: Self.k),
            "B": .init(shortcut: KeyShortcut(keyCode: 11, modifiers: [.command, .option], key: "B")),
        ])
        // The label does not matter, the key and its modifiers do.
        let same = KeyShortcut(keyCode: 40, modifiers: [.control, .option], key: "k")
        #expect(same.isSameKeys(as: Self.k))
        #expect(config.space(using: same, except: "B") == "A")
        #expect(config.space(using: same, except: "A") == nil)
        #expect(config.space(using: KeyShortcut(keyCode: 40, modifiers: [.command], key: "K"), except: "B") == nil)
    }

    @Test func anEntryWithOnlyAShortcutIsNotEmpty() {
        #expect(SpacesConfig.Entry(shortcut: Self.k).normalized.isEmpty == false)
        #expect(SpacesConfig.Entry(shortcut: KeyShortcut(keyCode: 40, modifiers: [], key: "K")).normalized.isEmpty)
    }
}
