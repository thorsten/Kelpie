import Foundation
import Testing
@testable import KelpieKit

@Suite struct SpaceActionTests {
    static let example = Data(#"""
    {
      "defaults": { "actions": [ { "name": "Pull", "run": "git pull" }, { "name": "Tests", "run": "make test" } ] },
      "phpMyFAQ": { "actions": [
        { "name": "Tests", "run": "composer test" },
        { "name": " Containers ", "run": " docker compose restart " }
      ] },
      "Voltopia": { "agent": "claude" }
    }
    """#.utf8)

    @Test func aSpaceHasTheDefaultsActionsAndItsOwn() throws {
        let config = try SpacesConfig(data: Self.example)
        // Without actions of its own: those of the defaults.
        #expect(config.actions(for: "Voltopia").map(\.name) == ["Pull", "Tests"])
        #expect(config.actions(for: "no entry at all").map(\.run) == ["git pull", "make test"])
        // An own action of the same name replaces the default one in its place.
        #expect(config.actions(for: "phpMyFAQ") == [
            SpaceAction(name: "Pull", run: "git pull"),
            SpaceAction(name: "Tests", run: "composer test"),
            SpaceAction(name: "Containers", run: "docker compose restart"),
        ])
        #expect(config.actions(for: SpacesConfig.defaultsKey).map(\.name) == ["Pull", "Tests"])
        #expect(SpacesConfig().actions(for: "phpMyFAQ").isEmpty)
    }

    @Test func anActionNeedsANameAndACommandAndNamesAreUnique() {
        let entry = SpacesConfig.Entry(actions: [
            SpaceAction(name: "A", run: "one"),
            SpaceAction(name: "", run: "nameless"),
            SpaceAction(name: "B", run: "   "),
            SpaceAction(name: "A", run: "again"),
            SpaceAction(name: String(repeating: "x", count: 60), run: "long"),
        ]).normalized
        #expect(entry.actions?.map(\.run) == ["one", "long"])
        #expect(entry.actions?[1].name.count == SpaceAction.maxNameLength)
        // Nothing left is the same as no actions, and such an entry is empty.
        let none = SpacesConfig.Entry(actions: [SpaceAction(name: " ", run: "x")]).normalized
        #expect(none.actions == nil)
        #expect(none.isEmpty)
        #expect(!entry.isEmpty)
    }

    @Test func tabIsReadAndOnlyTrueIsKept() throws {
        let config = try SpacesConfig(data: Data(#"""
        {"S":{"actions":[{"name":"Dev","run":"npm run dev","tab":true},{"name":"Tests","run":"make test","tab":false}]}}
        """#.utf8))
        #expect(config.actions(for: "S") == [
            SpaceAction(name: "Dev", run: "npm run dev", tab: true), SpaceAction(name: "Tests", run: "make test"),
        ])
        #expect(Wording.actionTyped("Dev", .de) == "„Dev“ läuft in einem Tab.")
        #expect(Wording.actionTyped("Dev", .en) == "'Dev' runs in a tab.")
    }

    @Test func noMoreThanTwelveAreOffered() {
        let many = (1...20).map { SpaceAction(name: "A\($0)", run: "true") }
        let config = SpacesConfig(entries: ["S": .init(actions: many)])
        #expect(config.actions(for: "S").count == SpaceAction.maxCount)
        #expect(config.actions(for: "S").first?.name == "A1")
    }

    @Test func aWronglyShapedListMakesTheFileInvalid() {
        #expect(throws: SpacesConfigError.self) {
            try SpacesConfig(data: Data(#"{"S":{"actions":{"Tests":"make test"}}}"#.utf8))
        }
    }

    @Test func theListCarriesTheNamesAndWhatRuns() throws {
        let spaces = [
            SpaceStatus(space: "A", state: .idle, terminals: 1, agents: []),
            SpaceStatus(space: "B", state: .off, terminals: 1, agents: []),
        ]
        let arranged = SpaceStatus.arranged(spaces, activeFirst: false, actions: { $0 == "A" ? ["Tests"] : [] })
        #expect(arranged[0].actions == ["Tests"])
        #expect(arranged[1].actions == nil)

        var running = arranged[0]
        running.running = "Tests"
        let line = DeckCodec.encode(.status(spaces: [running]))
        let text = String(decoding: line, as: UTF8.self)
        #expect(text.contains(#""actions":["Tests"]"#))
        #expect(text.contains(#""running":"Tests""#))
        #expect(try DeckCodec.decode(line.dropLast()) == .status(spaces: [running]))
        // A space without actions says nothing about them, as before 0.5.0.
        let plain = String(decoding: DeckCodec.encode(.status(spaces: [arranged[1]])), as: UTF8.self)
        #expect(!plain.contains("actions") && !plain.contains("running"))
    }

    @Test func theIPadAsksForAnActionByName() throws {
        let message = DeckMessage.action(id: "A-7", space: "phpMyFAQ", name: "Tests")
        let line = DeckCodec.encode(message)
        #expect(String(decoding: line, as: UTF8.self)
            == #"{"id":"A-7","name":"Tests","space":"phpMyFAQ","type":"action"}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == message)
        #expect(throws: DeckCodecError.self) {
            try DeckCodec.decode(Data(#"{"type":"action","id":"x","space":"S"}"#.utf8))
        }
    }

    @Test func aFailedActionIsNamedInBothLanguages() throws {
        let failed = SpaceProblem(.actionFailed, message: "x", action: "Tests", detail: "2 failures")
        #expect(failed.text(.de) == "„Tests“ ist fehlgeschlagen: 2 failures")
        #expect(failed.text(.en) == "'Tests' failed: 2 failures")
        #expect(SpaceProblem(.actionFailed, message: "x", action: "Tests").text(.de) == "„Tests“ ist fehlgeschlagen.")
        #expect(SpaceProblem(.actionTimeout, message: "x", action: "Tests", detail: "900").text(.en)
            == "'Tests' gave no result within 900 s and was ended.")
        #expect(SpaceProblem(.actionRunning, message: "x", action: "Tests").text(.de)
            == "Für diesen Space läuft schon „Tests“.")
        #expect(SpaceProblem(.unknownAction, message: "x", action: "Tests").text(.en)
            == "This space no longer has the action 'Tests'.")
        let line = DeckCodec.encode(.result(id: "1", ok: false, message: "x", problem: failed))
        #expect(try DeckCodec.decode(line.dropLast()) == .result(id: "1", ok: false, message: "x", problem: failed))
        #expect(Wording.actionDone("Tests", .de) == "„Tests“ ist fertig.")
        #expect(Wording.actionDone("Tests", .en) == "'Tests' is done.")
    }
}
