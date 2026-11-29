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
