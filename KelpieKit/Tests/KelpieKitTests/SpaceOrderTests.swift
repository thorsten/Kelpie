import Foundation
import Testing
@testable import KelpieKit

@Suite struct SpaceOrderTests {
    /// Alphabetical, as the list comes from the Mac's `hc ls`.
    static let spaces = [
        SpaceStatus(space: "A", state: .off, terminals: 1, agents: []),
        SpaceStatus(space: "B", state: .idle, terminals: 1, agents: []),
        SpaceStatus(space: "C", state: .blocked, terminals: 1, agents: []),
        SpaceStatus(space: "D", state: .busy, terminals: 1, agents: []),
        SpaceStatus(space: "E", state: .off, terminals: 1, agents: []),
    ]

    func names(activeFirst: Bool, pinned: Set<String> = [], order: [String: Int] = [:]) -> String {
        SpaceStatus.arranged(
            Self.spaces, activeFirst: activeFirst, pinned: pinned.contains, order: { order[$0] }
        ).map(\.space).joined()
    }

    @Test func withoutAnythingSetNothingChanges() {
        #expect(names(activeFirst: false) == "ABCDE")
        #expect(names(activeFirst: true) == "CDBAE")
    }

    @Test func pinnedSpacesComeFirstAndDoNotMoveWithTheirState() {
        // E is off and still leads; the others follow by their state.
        #expect(names(activeFirst: true, pinned: ["E"]) == "ECDBA")
        #expect(names(activeFirst: true, pinned: ["E", "A"]) == "AECDB")
        #expect(names(activeFirst: false, pinned: ["D"]) == "DABCE")
    }

    @Test func aLowerOrderComesFirstAndSpacesWithoutOneFollowByName() {
        #expect(names(activeFirst: false, order: ["E": 1, "C": 2]) == "ECABD")
        #expect(names(activeFirst: false, order: ["D": -1, "A": 5]) == "DABCE")
        // Equal numbers keep the alphabet.
        #expect(names(activeFirst: false, order: ["E": 1, "B": 1]) == "BEACD")
    }

    @Test func withActiveFirstTheOrderCountsWithinAState() {
        // A and E are both off: E is put before A, but neither passes the active ones.
        #expect(names(activeFirst: true, order: ["E": 1]) == "CDBEA")
    }

    @Test func amongPinnedSpacesTheOrderDecides() {
        #expect(names(activeFirst: true, pinned: ["A", "E"], order: ["E": 1]) == "EACDB")
    }

    @Test func pinnedAndOrderComeFromTheSpacesOwnEntry() throws {
        let config = try SpacesConfig(data: Data(#"""
        {"defaults":{"pinned":true,"order":3},"A":{"pinned":true,"order":2},"B":{"pinned":false},"C":{"order":-4}}
        """#.utf8))
        #expect(config.isPinned("A"))
        #expect(!config.isPinned("B"))
        #expect(!config.isPinned("no entry"))
        #expect(!config.isPinned(SpacesConfig.defaultsKey))
        #expect(config.order(for: "A") == 2)
        #expect(config.order(for: "C") == -4)
        #expect(config.order(for: "B") == nil)
        #expect(config.order(for: SpacesConfig.defaultsKey) == nil)
        // An entry with only a place or a pin is worth keeping; "pinned": false is not.
        #expect(!SpacesConfig.Entry(order: 0).normalized.isEmpty)
        #expect(!SpacesConfig.Entry(pinned: true).normalized.isEmpty)
        #expect(SpacesConfig.Entry(pinned: false).normalized.isEmpty)
        #expect(throws: SpacesConfigError.self) { try SpacesConfig(data: Data(#"{"A":{"order":"first"}}"#.utf8)) }
    }
}
