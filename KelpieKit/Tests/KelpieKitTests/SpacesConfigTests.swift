import Foundation
import Testing
@testable import KelpieKit

@Suite struct SpacesConfigTests {
    static let example = Data(#"""
    {
      "defaults": { "agent": "sandbox run claude --fast" },
      "prospektor": { "up": "docker compose up -d", "down": "docker compose down" },
      "download.phpmyfaq.de": { "agent": "none" },
      "Voltopia": { "agent": "claude", "comment": "unknown keys are ignored" }
    }
    """#.utf8)

    @Test func withoutFileEverySpaceUsesTheBuiltInAgentAndNoHooks() {
        let config = SpacesConfig()
        #expect(config.agentCommand(for: "anything") == "sandbox run claude")
        #expect(config.hook(.up, for: "anything") == nil)
        #expect(config.hook(.down, for: "anything") == nil)
    }

    @Test func missingFileIsTheEmptyConfiguration() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString).json")
        #expect(try SpacesConfig.load(from: url) == SpacesConfig())
    }

    @Test func defaultsOverrideTheFallback() throws {
        let config = try SpacesConfig(data: Self.example)
        #expect(config.agentCommand(for: "phpMyFAQ") == "sandbox run claude --fast")
        #expect(config.agentCommand(for: "prospektor") == "sandbox run claude --fast")
    }

    @Test func spaceEntryOverridesDefaults() throws {
        let config = try SpacesConfig(data: Self.example)
        #expect(config.agentCommand(for: "Voltopia") == "claude")
        #expect(config.hook(.up, for: "prospektor") == "docker compose up -d")
        #expect(config.hook(.down, for: "prospektor") == "docker compose down")
        #expect(config.hook(.up, for: "Voltopia") == nil)
    }

    @Test func agentNoneMeansNoAgent() throws {
        let config = try SpacesConfig(data: Self.example)
        #expect(config.agentCommand(for: "download.phpmyfaq.de") == nil)
    }

    @Test func fallbackComesFromTheCaller() throws {
        let config = try SpacesConfig(data: Data(#"{"a":{"up":"true"}}"#.utf8))
        #expect(config.agentCommand(for: "a", fallback: "claude") == "claude")
        #expect(config.agentCommand(for: "a", fallback: "none") == nil)
    }

    @Test func loadsFromDisk() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString).json")
        try Self.example.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try SpacesConfig.load(from: url).agentCommand(for: "Voltopia") == "claude")
    }

    @Test func invalidFileThrows() {
        #expect(throws: SpacesConfigError.self) { try SpacesConfig(data: Data("[1,2]".utf8)) }
        #expect(throws: SpacesConfigError.self) { try SpacesConfig(data: Data(#"{"a":{"agent":5}}"#.utf8)) }
    }
}

@Suite struct HiddenAndArrangedTests {
    func space(_ name: String, _ state: SpaceState) -> SpaceStatus {
        SpaceStatus(space: name, state: state, terminals: 1, agents: [])
    }

    @Test func hiddenComesOnlyFromTheSpacesOwnEntry() throws {
        let config = try SpacesConfig(data: Data(#"""
        { "defaults": { "hidden": true }, "A": { "hidden": true }, "B": { "hidden": false }, "C": { "agent": "none" } }
        """#.utf8))
        #expect(config.isHidden("A"))
        #expect(config.isHidden("B") == false)
        #expect(config.isHidden("C") == false)
        #expect(config.isHidden("unknown") == false)
        #expect(config.isHidden("defaults") == false)
    }

    @Test func theIconComesFromTheSpacesOwnEntryAndMustLookLikeASymbolName() throws {
        let config = try SpacesConfig(data: Data(#"""
        { "defaults": { "icon": "star" }, "A": { "icon": " shippingbox.fill " }, "B": { "icon": "Not A Symbol!" },
          "C": { "icon": "" }, "D": { "icon": "4k.tv" } }
        """#.utf8))
        #expect(config.icon(for: "A") == "shippingbox.fill")
        #expect(config.icon(for: "B") == nil)
        #expect(config.icon(for: "C") == nil)
        #expect(config.icon(for: "D") == "4k.tv")
        // `defaults` gives no symbol to everyone, and is no space itself.
        #expect(config.icon(for: "unknown") == nil)
        #expect(config.icon(for: "defaults") == nil)
        #expect(SpacesConfig.isSymbolName(String(repeating: "a", count: 65)) == false)
        #expect(SpacesConfig.Entry(icon: "  ").normalized.isEmpty)
        #expect(SpacesConfig.Entry(icon: "globe").normalized.isEmpty == false)

        let spaces = [space("A", .idle), space("B", .off)]
        let arranged = SpaceStatus.arranged(spaces, activeFirst: false, icon: config.icon(for:))
        #expect(arranged.map(\.icon) == ["shippingbox.fill", nil])
        // On the wire only where there is one.
        #expect(String(decoding: DeckCodec.encode(.status(spaces: arranged)), as: UTF8.self)
            == #"{"spaces":[{"agents":[],"icon":"shippingbox.fill","space":"A","state":"idle","terminals":1},{"agents":[],"space":"B","state":"off","terminals":1}],"type":"status"}"# + "\n")
    }

    @Test func normalizedDropsHiddenFalse() {
        #expect(SpacesConfig.Entry(hidden: false).normalized.isEmpty)
        #expect(SpacesConfig.Entry(hidden: true).normalized.isEmpty == false)
    }

    @Test func activeFirstOrdersByNeedAndKeepsTheAlphabetWithinAGroup() {
        let spaces = [
            space("a", .off), space("b", .idle), space("c", .busy), space("d", .blocked),
            space("e", .off), space("f", .busy), space("g", .idle), space("h", .blocked),
        ]
        #expect(SpaceStatus.arranged(spaces, activeFirst: true).map(\.space) == ["d", "h", "c", "f", "b", "g", "a", "e"])
        #expect(SpaceStatus.arranged(spaces, activeFirst: false).map(\.space) == ["a", "b", "c", "d", "e", "f", "g", "h"])
    }

    @Test func hiddenSpacesAreLeftOutEitherWay() {
        let spaces = [space("a", .off), space("b", .blocked), space("c", .idle)]
        let hidden: (String) -> Bool = { $0 == "b" }
        #expect(SpaceStatus.arranged(spaces, hidden: hidden, activeFirst: true).map(\.space) == ["c", "a"])
        #expect(SpaceStatus.arranged(spaces, hidden: hidden, activeFirst: false).map(\.space) == ["a", "c"])
    }
}

@Suite struct AttentionTests {
    @Test func theListAsksForTheMostUrgentState() {
        func space(_ state: SpaceState) -> SpaceStatus {
            SpaceStatus(space: "\(state)", state: state, terminals: 1, agents: [])
        }
        #expect(SpaceStatus.attention(in: []) == nil)
        #expect(SpaceStatus.attention(in: [space(.off), space(.idle)]) == nil)
        #expect(SpaceStatus.attention(in: [space(.idle), space(.busy)]) == .busy)
        #expect(SpaceStatus.attention(in: [space(.busy), space(.blocked), space(.off)]) == .blocked)
    }
}

@Suite struct NotifyFinishedTests {
    let config = try! SpacesConfig(data: Data(#"""
    { "A": { "notifyFinished": true }, "B": { "notifyFinished": false }, "C": { "agent": "none" } }
    """#.utf8))

    @Test func aSpacesOwnEntryDecidesWhateverTheSwitchSays() {
        #expect(config.notifiesWhenFinished("A", fallback: false))
        #expect(config.notifiesWhenFinished("A", fallback: true))
        #expect(config.notifiesWhenFinished("B", fallback: true) == false)
        #expect(config.notifiesWhenFinished("B", fallback: false) == false)
    }

    @Test func withoutAnEntryTheSwitchApplies() {
        #expect(config.notifiesWhenFinished("C", fallback: true))
        #expect(config.notifiesWhenFinished("C", fallback: false) == false)
        #expect(config.notifiesWhenFinished("unknown", fallback: true))
        #expect(SpacesConfig().notifiesWhenFinished("x", fallback: false) == false)
    }

    @Test func defaultsSitBetweenTheSpaceAndTheSwitch() throws {
        let config = try SpacesConfig(data: Data(#"""
        { "defaults": { "notifyFinished": true }, "quiet": { "notifyFinished": false }, "other": {} }
        """#.utf8))
        #expect(config.notifiesWhenFinished("other", fallback: false))
        #expect(config.notifiesWhenFinished("unknown", fallback: false))
        #expect(config.notifiesWhenFinished("quiet", fallback: true) == false)
    }

    @Test func knowsWhetherAnyEntryAsksForIt() throws {
        #expect(config.anyEntryNotifiesWhenFinished)
        #expect(SpacesConfig().anyEntryNotifiesWhenFinished == false)
        #expect(try SpacesConfig(data: Data(#"{"B":{"notifyFinished":false}}"#.utf8)).anyEntryNotifiesWhenFinished == false)
    }

    @Test func bothValuesAreWorthKeepingAnEntry() {
        #expect(SpacesConfig.Entry(notifyFinished: false).normalized.isEmpty == false)
        #expect(SpacesConfig.Entry(notifyFinished: true).normalized.isEmpty == false)
        #expect(SpacesConfig.Entry().normalized.isEmpty)
    }
}
