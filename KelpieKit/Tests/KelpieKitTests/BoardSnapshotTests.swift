import Foundation
import Testing
@testable import KelpieKit

@Suite struct BoardSnapshotTests {
    static let spaces = [
        SpaceStatus(space: "billing", state: .blocked, terminals: 1, agents: [
            AgentStatus(address: "t1", agent: "claude-code", status: "blocked", msg: "May I?", kind: "permission"),
        ]),
        SpaceStatus(space: "mobile-app", state: .blocked, terminals: 1, agents: [
            AgentStatus(address: "t2", agent: "claude-code", status: "error", msg: "Rate limit"),
        ]),
        SpaceStatus(space: "website", state: .busy, terminals: 1, agents: [
            AgentStatus(address: "t3", agent: "claude-code", status: "working", msg: "Running tests"),
        ]),
        SpaceStatus(space: "api", state: .idle, terminals: 1, agents: [
            AgentStatus(address: "t4", agent: "claude-code", status: "idle"),
        ]),
        SpaceStatus(space: "blog", state: .off, terminals: 1, agents: []),
    ]
    static let date = Date(timeIntervalSince1970: 1_796_040_000)

    @Test func keepsTheListOfTheMenuWithoutTheAgentsTexts() throws {
        let snapshot = BoardSnapshot(Self.spaces, language: .de, date: Self.date)
        #expect(snapshot.spaces.map(\.name) == ["billing", "mobile-app", "website", "api", "blog"])
        #expect(snapshot.spaces.map { $0.stateLabel(.de) } == ["blockiert", "Fehler", "arbeitet", "bereit", "aus"])
        #expect(snapshot.spaces[1].stateLabel(.en) == "Error")
        #expect(snapshot.isRunning)

        // What an agent says is not written: it is private and changes all the time.
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString)/board.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try snapshot.write(to: url)
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(!text.contains("May I?") && !text.contains("Running tests") && !text.contains("Rate limit"))
        #expect(BoardSnapshot.read(from: url) == snapshot)
    }

    @Test func aNewTextUnderTheSameStateIsNothingToRedraw() {
        let before = BoardSnapshot(Self.spaces, language: .de, date: Self.date)
        var spaces = Self.spaces
        spaces[2].agents[0].msg = "Still running tests"
        let after = BoardSnapshot(spaces, language: .de, date: Self.date + 60)
        #expect(after.showsTheSame(as: before))

        spaces[2].state = .idle
        #expect(!BoardSnapshot(spaces, language: .de, date: Self.date).showsTheSame(as: before))
        #expect(!BoardSnapshot(Self.spaces, language: .en, date: Self.date).showsTheSame(as: before))
        var quit = before
        quit.isRunning = false
        #expect(!quit.showsTheSame(as: before))
    }

    @Test func sumsUpWhatNeedsYouFirst() {
        let german = BoardSnapshot(Self.spaces, language: .de, date: Self.date)
        #expect(german.summary().map(\.text) == ["2 brauchen dich", "1 arbeitet", "1 bereit"])
        #expect(german.summary().map(\.state) == [.blocked, .busy, .idle])
        let english = BoardSnapshot([Self.spaces[0], Self.spaces[2]], language: .en, date: Self.date)
        #expect(english.summary().map(\.text) == ["1 needs you", "1 working"])

        let off = BoardSnapshot([Self.spaces[4]], language: .de, date: Self.date)
        #expect(off.summary().isEmpty)
        #expect(off.allOffText() == "Alle Spaces sind aus")
        #expect(BoardSnapshot([], language: .en, date: Self.date).allOffText() == "No spaces")
    }

    @Test func aMissingOrForeignFileIsNoSnapshot() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString)/board.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(BoardSnapshot.read(from: url) == nil)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(BoardSnapshot.read(from: url) == nil)
    }
}
