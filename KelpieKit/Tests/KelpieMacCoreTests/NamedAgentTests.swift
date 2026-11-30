import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

@Suite @MainActor struct NamedAgentTests {
    static let config = SpacesConfig(entries: [
        "defaults": .init(agents: [
            NamedAgent(name: "Codex", run: "sandbox run codex"),
            NamedAgent(name: "Plain", run: "claude"),
        ]),
        "Voltopia": .init(up: "make up", agents: [
            NamedAgent(name: " Codex ", run: " codex --full-auto "),
            NamedAgent(name: "Gemini", run: "gemini"),
            NamedAgent(name: "Gemini", run: "second of that name"),
            NamedAgent(name: "No command", run: "  "),
            NamedAgent(name: "", run: "no name"),
        ]),
    ])

    @Test func aSpaceHasTheDefaultsAgentsAndItsOwn() {
        // The own one of the same name takes the default's place; names and commands
        // are trimmed, incomplete lines dropped, of two with one name the first counts.
        #expect(Self.config.namedAgents(for: "Voltopia") == [
            NamedAgent(name: "Codex", run: "codex --full-auto"),
            NamedAgent(name: "Plain", run: "claude"),
            NamedAgent(name: "Gemini", run: "gemini"),
        ])
        #expect(Self.config.namedAgents(for: "phpMyFAQ").map(\.name) == ["Codex", "Plain"])
        #expect(SpacesConfig().namedAgents(for: "Voltopia").isEmpty)
        // The usual agent is not touched by them.
        #expect(Self.config.agentCommand(for: "Voltopia") == SpacesConfig.builtInAgent)

        let many = SpacesConfig(entries: ["A": .init(agents: (1...12).map { NamedAgent(name: "A\($0)", run: "run") })])
        #expect(many.namedAgents(for: "A").count == NamedAgent.maxCount)
        #expect(SpacesConfig.Entry(agents: [NamedAgent(name: "Codex", run: "codex")]).normalized.isEmpty == false)
        #expect(SpacesConfig.Entry(agents: [NamedAgent(name: "Codex", run: "")]).normalized.isEmpty)
    }

    @Test func readsThemFromTheFileAndWritesThemBack() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString)/spaces.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(agents: [NamedAgent(name: "Codex", run: "sandbox run codex")]), for: "A")
        #expect(try file.current().namedAgents(for: "A") == [NamedAgent(name: "Codex", run: "sandbox run codex")])
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(text.contains(#""name" : "Codex""#) && text.contains(#""run" : "sandbox run codex""#))
        try file.setEntry(.init(), for: "A")
        #expect(try file.current().entries["A"] == nil)

        let json = #"{"A": {"agent": "claude", "agents": [{"name": "Codex", "run": "codex"}]}}"#
        let config = try SpacesConfig(data: Data(json.utf8))
        #expect(config.namedAgents(for: "A") == [NamedAgent(name: "Codex", run: "codex")])
        #expect(config.agentCommand(for: "A") == "claude")
    }

    @Test func startsASpaceThatIsOffWithTheNamedCommandAfterTheUpHook() async throws {
        let rig = try Rig(config: Self.config)
        let outcome = await rig.controller.start(space: "Voltopia", with: "Codex")
        #expect(outcome.ok)
        #expect(outcome.message == "started 'codex --full-auto' in t9")
        #expect(await rig.hooks.runs == [.init(command: "make up", cwd: "/Users/thorsten/htdocs/Voltopia")])
        // The command from the configuration, typed into the first free shell.
        #expect(await rig.hc.actions == [.send("t9", "codex --full-auto")])
    }

    @Test func refusesANameItDoesNotKnowAndASpaceWhereAnAgentRuns() async throws {
        let rig = try Rig(config: Self.config)
        let unknown = await rig.controller.start(space: "Voltopia", with: "rm -rf /")
        #expect(unknown.ok == false)
        #expect(unknown.problem?.code == SpaceProblem.Code.unknownAgent.rawValue)
        #expect(unknown.problem?.action == "rm -rf /")
        // phpMyFAQ has an idle agent in its first tab.
        let running = await rig.controller.start(space: "phpMyFAQ", with: "Codex")
        #expect(running.ok == false)
        #expect(running.problem?.code == SpaceProblem.Code.alreadyRunning.rawValue)
        #expect(running.problem?.text(.de) == "In diesem Space läuft schon ein Agent; „Codex“ wurde nicht gestartet.")
        #expect(await rig.controller.start(space: "Nowhere", with: "Codex").problem?.code == SpaceProblem.Code.unknownSpace.rawValue)
        // Nothing was typed and no hook ran.
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.hooks.runs.isEmpty)
    }

    @Test func aFailedUpHookStartsNoNamedAgent() async throws {
        let rig = try Rig(config: Self.config)
        await rig.hooks.setFailure(HookError(command: "make up", reason: "no docker"))
        let outcome = await rig.controller.start(space: "Voltopia", with: "Gemini")
        #expect(outcome.ok == false)
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func startAndStopForAnAutomationNeverDoTheOpposite() async throws {
        let rig = try Rig()
        let store = SpaceStore(
            controller: rig.controller,
            arrange: { SpaceStatus.arranged($0, hidden: { $0 == "www.phpmyfaq.de" }, activeFirst: false) }
        )
        await store.refresh()
        // phpMyFAQ has an idle agent: "start" leaves it, and sends nothing.
        let already = await store.start("phpMyFAQ")
        #expect(already.ok)
        #expect(await rig.hc.actions.isEmpty)
        // Voltopia is off: "stop" leaves it, "start" starts the usual agent.
        #expect(await store.stopIfIdle("Voltopia").ok)
        #expect(await rig.hc.actions.isEmpty)
        #expect(await store.start("Voltopia").ok)
        #expect(await rig.hc.actions == [.send("t9", "sandbox run claude")])
        #expect(store.spaces.first { $0.space == "Voltopia" }?.state != .off)

        // A space that works is not stopped without someone to confirm.
        await rig.hc.setStatus("working", of: "t1")
        await store.refresh()
        let busy = await store.stopIfIdle("phpMyFAQ")
        #expect(busy.ok == false)
        #expect(busy.problem?.code == SpaceProblem.Code.busy.rawValue)
        await rig.hc.setStatus("idle", of: "t1")
        await store.refresh()
        #expect(await store.stopIfIdle("phpMyFAQ").ok)
        #expect(await rig.hc.actions.last == .send("t1", "/exit"))

        // Hidden and unknown spaces are not touched.
        let count = await rig.hc.actions.count
        #expect(await store.start("www.phpmyfaq.de").problem?.code == SpaceProblem.Code.unknownSpace.rawValue)
        #expect(await store.stopIfIdle("Nowhere").problem?.code == SpaceProblem.Code.unknownSpace.rawValue)
        #expect(await rig.hc.actions.count == count)
    }

    @Test func theStoreListsTheNamesAndStartsOnlyWhatItLists() async throws {
        let rig = try Rig(config: Self.config)
        let config = Self.config
        let store = SpaceStore(
            controller: rig.controller,
            arrange: {
                SpaceStatus.arranged($0, activeFirst: false, starters: { config.namedAgents(for: $0).map(\.name) })
            }
        )
        await store.refresh()
        #expect(store.spaces.first { $0.space == "Voltopia" }?.starters == ["Codex", "Plain", "Gemini"])
        let line = String(decoding: DeckCodec.encode(.status(spaces: store.spaces)), as: UTF8.self)
        // Names only: no command crosses the cable.
        #expect(line.contains(#""starters":["Codex","Plain","Gemini"]"#))
        #expect(!line.contains("full-auto") && !line.contains("sandbox run codex"))

        #expect(await store.start("Voltopia", with: "Nope").problem?.code == SpaceProblem.Code.unknownAgent.rawValue)
        #expect(await store.start("Hidden", with: "Codex").problem?.code == SpaceProblem.Code.unknownSpace.rawValue)
        #expect(await rig.hc.actions.isEmpty)

        #expect(await store.start("Voltopia", with: "Gemini").ok)
        #expect(await rig.hc.actions == [.send("t9", "gemini")])
        #expect(store.toggling.isEmpty)
    }
}
