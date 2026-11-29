import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

@Suite struct SpacesConfigFileTests {
    @Test func reloadsWhenTheFileChanges() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SpacesConfigFile(url: url)
        #expect(try file.current() == SpacesConfig())

        try Data(#"{"A":{"agent":"none"}}"#.utf8).write(to: url)
        #expect(try file.current().agentCommand(for: "A") == nil)

        try Data(#"{"A":{"agent":"claude --continue"}}"#.utf8).write(to: url)
        #expect(try file.current().agentCommand(for: "A") == "claude --continue")

        try Data("{ broken".utf8).write(to: url)
        #expect(throws: SpacesConfigError.self) { try file.current() }
        #expect(file.problem?.contains("spaces.json") == true)

        try FileManager.default.removeItem(at: url)
        #expect(try file.current() == SpacesConfig())
    }
}

@Suite struct SpacesConfigFileWriteTests {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "kelpie-\(UUID().uuidString)/nested/spaces.json")

    func cleanup() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }

    func json() throws -> [String: [String: String]] {
        try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: url))
    }

    @Test func createsTheFileAndItsFolder() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agent: "claude", up: "make up"), for: "Voltopia")
        #expect(try json() == ["Voltopia": ["agent": "claude", "up": "make up"]])
        #expect(try file.current().agentCommand(for: "Voltopia") == "claude")
        #expect(try file.current().hook(.up, for: "Voltopia") == "make up")
    }

    @Test func changesOnlyTheNamedEntryAndKeepsUnknownKeys() throws {
        defer { cleanup() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"""
        {
          "defaults": { "agent": "sandbox run claude" },
          "prospektor": { "up": "docker compose up -d", "down": "docker compose down", "note": "mine" },
          "download.phpmyfaq.de": { "agent": "none" }
        }
        """#.utf8).write(to: url)
        let file = SpacesConfigFile(url: url)
        #expect(try file.current().hook(.down, for: "prospektor") == "docker compose down")

        try file.setEntry(.init(agent: "claude", up: "docker compose up -d"), for: "prospektor")
        #expect(try json() == [
            "defaults": ["agent": "sandbox run claude"],
            "prospektor": ["agent": "claude", "up": "docker compose up -d", "note": "mine"],
            "download.phpmyfaq.de": ["agent": "none"],
        ])
        #expect(try file.current().hook(.down, for: "prospektor") == nil)
    }

    @Test func anEntryWithoutValuesIsRemovedAndEmptyTextCountsAsUnset() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agent: "none"), for: "A")
        try file.setEntry(.init(agent: "  claude  ", up: "", down: "   "), for: "B")
        #expect(try json() == ["A": ["agent": "none"], "B": ["agent": "claude"]])
        try file.setEntry(.init(), for: "A")
        #expect(try json() == ["B": ["agent": "claude"]])
        #expect(try file.current().agentCommand(for: "A") == "sandbox run claude")
    }

    @Test func writesAndRemovesHidden() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agent: "claude", hidden: true), for: "A")
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String: Any]]
        #expect(raw?["A"]?["hidden"] as? Bool == true)
        #expect(try file.current().isHidden("A"))

        try file.setEntry(.init(agent: "claude", hidden: false), for: "A")
        #expect(try json() == ["A": ["agent": "claude"]])
        #expect(try file.current().isHidden("A") == false)

        // Hidden alone is a reason to keep the entry.
        try file.setEntry(.init(hidden: true), for: "B")
        #expect(try file.current().isHidden("B"))
        #expect(try file.current().agentCommand(for: "B") == "sandbox run claude")
    }

    @Test func writesNotifyFinishedInBothDirectionsAndRemovesIt() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(notifyFinished: true), for: "A")
        try file.setEntry(.init(agent: "claude", notifyFinished: false), for: "B")
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String: Any]]
        #expect(raw?["A"]?["notifyFinished"] as? Bool == true)
        #expect(raw?["B"]?["notifyFinished"] as? Bool == false)
        #expect(try file.current().notifiesWhenFinished("A", fallback: false))
        #expect(try file.current().notifiesWhenFinished("B", fallback: true) == false)

        // Back to "as the default says": the key goes, and with it an entry that had nothing else.
        try file.setEntry(.init(), for: "A")
        try file.setEntry(.init(agent: "claude"), for: "B")
        #expect(try json() == ["B": ["agent": "claude"]])
        #expect(try file.current().notifiesWhenFinished("B", fallback: true))
    }

    @Test func writesAndRemovesTheIcon() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agent: "claude", icon: " globe "), for: "A")
        #expect(try file.current().icon(for: "A") == "globe")
        #expect(String(decoding: try Data(contentsOf: url), as: UTF8.self).contains(#""icon" : "globe""#))
        try file.setEntry(.init(agent: "claude"), for: "A")
        #expect(try file.current().icon(for: "A") == nil)
        #expect(try file.current().agentCommand(for: "A") == "claude")
    }

    @Test func writesTheDefaults() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agent: "claude --continue"), for: "defaults")
        let config = try file.current()
        #expect(config.agentCommand(for: "anything") == "claude --continue")
        #expect(config.agentSource(for: "anything") == .defaults)
        try file.setEntry(.init(agent: "none"), for: "anything")
        #expect(try file.current().agentSource(for: "anything") == .space)
        #expect(try file.current().agentSource(for: "other") == .defaults)
        #expect(try file.current().configuredSpaces == ["anything"])
    }

    @Test func neverOverwritesAFileItCannotRead() throws {
        defer { cleanup() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let broken = Data(#"{ "prospektor": { "up": "docker compose up -d" "#.utf8)
        try broken.write(to: url)
        let file = SpacesConfigFile(url: url)
        #expect(throws: SpacesConfigError.self) { try file.setEntry(.init(agent: "claude"), for: "A") }
        #expect(try Data(contentsOf: url) == broken)
    }

    @Test func aWriteIsVisibleAtOnceEvenWithinTheSameInstant() throws {
        defer { cleanup() }
        let file = SpacesConfigFile(url: url)
        for index in 0..<20 {
            // Same length every time, so only the content tells the versions apart.
            try file.setEntry(.init(agent: "agent-\(index % 10)"), for: "A")
            #expect(try file.current().agentCommand(for: "A") == "agent-\(index % 10)")
        }
    }
}
