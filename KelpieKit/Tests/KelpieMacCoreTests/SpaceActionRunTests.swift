import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

@Suite @MainActor struct SpaceActionRunTests {
    static let config = SpacesConfig(entries: [
        "defaults": .init(actions: [SpaceAction(name: "Pull", run: "git pull")]),
        "Voltopia": .init(up: "make up", actions: [SpaceAction(name: "Tests", run: "make test")]),
    ])

    func makeStore(_ rig: Rig, clock: TestClock = TestClock(9_000)) async -> SpaceStore {
        let config = Self.config
        let store = SpaceStore(
            controller: rig.controller,
            arrange: { SpaceStatus.arranged($0, activeFirst: false, actions: { config.actions(for: $0).map(\.name) }) },
            now: { clock.date }
        )
        await store.refresh()
        return store
    }

    @Test func runsTheCommandFromTheConfigurationInTheSpacesFolder() async throws {
        let rig = try Rig(config: Self.config)
        let outcome = await rig.controller.runAction("Tests", space: "Voltopia")
        #expect(outcome.ok)
        #expect(outcome.message == "ran 'Tests' for 'Voltopia'")
        // The folder of the first tab, as for a hook; with the longer time of an action.
        #expect(await rig.hooks.runs == [.init(command: "make test", cwd: "/Users/thorsten/htdocs/Voltopia")])
        #expect(await rig.hooks.timeouts == [HookTimeout.action])
        // Nothing was typed into a terminal, and the space's agent does not matter.
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.controller.runAction("Pull", space: "phpMyFAQ").ok)
        #expect(await rig.hooks.runs.last == .init(command: "git pull", cwd: "/Users/thorsten/htdocs/phpMyFAQ"))
    }

    static let typedConfig = SpacesConfig(entries: [
        "Voltopia": .init(actions: [SpaceAction(name: "Dev server", run: "npm run dev", tab: true)]),
        "phpMyFAQ": .init(actions: [SpaceAction(name: "Log", run: "tail -f var/log", tab: true)]),
        "phpMyFAQ-4.1": .init(actions: [SpaceAction(name: "Log", run: "tail -f var/log", tab: true)]),
    ])

    @Test func anActionForATabIsTypedIntoTheHighestFreeShellAtItsPrompt() async throws {
        let rig = try Rig(config: Self.typedConfig)
        // Voltopia has the shells t9 (tab 1) and t9b (tab 2); the agent would take t9.
        let outcome = await rig.controller.runAction("Dev server", space: "Voltopia")
        #expect(outcome.ok)
        #expect(outcome.message == "typed 'Dev server' into t9b")
        #expect(await rig.hc.actions == [.send("t9b", "npm run dev")])
        // Nothing ran out of sight.
        #expect(await rig.hooks.runs.isEmpty)

        // A shell that runs a program is passed over.
        await rig.hc.setOccupiedShells(["t9b"])
        #expect(await rig.controller.runAction("Dev server", space: "Voltopia").message == "typed 'Dev server' into t9")
        // In phpMyFAQ the agent sits in tab 1; the shells are t1h (tab 2) and t12 (tab 3).
        #expect(await rig.controller.runAction("Log", space: "phpMyFAQ").message == "typed 'Log' into t12")
        #expect(await rig.hc.actions.count == 3)
    }

    @Test func withoutAShellAtItsPromptNothingIsTyped() async throws {
        let rig = try Rig(config: Self.typedConfig)
        await rig.hc.setOccupiedShells(["t9", "t9b"])
        let busy = await rig.controller.runAction("Dev server", space: "Voltopia")
        #expect(busy.ok == false)
        #expect(busy.problem?.code == SpaceProblem.Code.noFreeShell.rawValue)
        // A space whose only terminal runs the agent has no shell at all: the agent is
        // never typed into.
        let none = await rig.controller.runAction("Log", space: "phpMyFAQ-4.1")
        #expect(none.problem?.code == SpaceProblem.Code.noFreeShell.rawValue)
        #expect(await rig.hc.actions.isEmpty)

        // What hc refuses comes back as its problem.
        await rig.hc.setOccupiedShells([])
        await rig.hc.setSendError(.failed(command: "send", exitCode: 1, kind: nil, message: "boom"), for: "t9b")
        #expect(await rig.controller.runAction("Dev server", space: "Voltopia").problem?.code == "hc_failed")
    }

    @Test func theListSaysWhichActionsAreTyped() async throws {
        let config = SpacesConfig(entries: ["Voltopia": .init(actions: [
            SpaceAction(name: "Tests", run: "make test"),
            SpaceAction(name: "Dev server", run: "npm run dev", tab: true),
        ])])
        let arranged = SpaceStatus.arranged(
            [SpaceStatus(space: "Voltopia", state: .off, terminals: 2, agents: [])], activeFirst: false,
            actions: { config.actions(for: $0).map(\.name) },
            typed: { config.actions(for: $0).filter(\.isTyped).map(\.name) }
        )
        #expect(arranged[0].actions == ["Tests", "Dev server"])
        #expect(arranged[0].typed == ["Dev server"])
        let line = DeckCodec.encode(.status(spaces: arranged))
        #expect(String(decoding: line, as: UTF8.self).contains(#""typed":["Dev server"]"#))
        #expect(try DeckCodec.decode(line.dropLast()) == .status(spaces: arranged))
    }

    @Test func aHookStillGetsItsOwnTime() async throws {
        let rig = try Rig(config: Self.config)
        _ = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hooks.timeouts == [HookTimeout.hook])
    }

    @Test func aNameThatIsNotConfiguredRunsNothing() async throws {
        let rig = try Rig(config: Self.config)
        let unknown = await rig.controller.runAction("rm -rf ~", space: "Voltopia")
        #expect(unknown.ok == false)
        #expect(unknown.problem?.code == SpaceProblem.Code.unknownAction.rawValue)
        #expect(unknown.problem?.action == "rm -rf ~")
        // "Tests" belongs to Voltopia only.
        #expect(await rig.controller.runAction("Tests", space: "phpMyFAQ").problem?.code == "unknown_action")
        #expect(await rig.controller.runAction("Pull", space: "nope").problem?.code == "unknown_space")
        #expect(await rig.hooks.runs.isEmpty)
    }

    @Test func aFailureIsReportedInTheActionsNameAndKeepsItsOutputOnTheMac() async throws {
        let rig = try Rig(config: Self.config)
        let store = await makeStore(rig)
        #expect(store.spaces.first { $0.space == "Voltopia" }?.actions == ["Pull", "Tests"])
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.actions == ["Pull"])
        let lines = ["test_login ... FAILED", "2 failures"]
        await rig.hooks.setFailure(HookError(command: "make test", reason: lines[1], output: lines))

        let failed = await store.runAction("Tests", in: "Voltopia")
        #expect(failed.ok == false)
        #expect(failed.problem == SpaceProblem(
            .actionFailed, message: "action 'Tests' failed: 2 failures", action: "Tests", detail: "2 failures"
        ))
        // The command does not cross the cable, only the action's name.
        #expect(failed.problem?.command == nil)
        #expect(store.hookFailures == [HookFailure(
            space: "Voltopia", action: "Tests", command: "make test", output: lines,
            date: Date(timeIntervalSince1970: 9_000)
        )])

        // A hook of the same space failing is a note of its own, and a successful
        // toggle clears only that one.
        _ = await store.toggle("Voltopia", force: false)
        #expect(store.hookFailures.map(\.action) == ["Tests", nil])
        await rig.hooks.setFailure(nil)
        #expect(await store.toggle("Voltopia", force: false).ok)
        #expect(store.hookFailures.map(\.action) == ["Tests"])

        // The action works again: its note goes.
        #expect(await store.runAction("Tests", in: "Voltopia").ok)
        #expect(store.hookFailures.isEmpty)

        await rig.hooks.setFailure(HookError(command: "make test", reason: "no result within 900 s", timeoutSeconds: 900))
        let late = await store.runAction("Tests", in: "Voltopia")
        #expect(late.problem?.code == SpaceProblem.Code.actionTimeout.rawValue)
        #expect(late.problem?.detail == "900")
        store.dismiss(store.hookFailures[0])
        #expect(store.hookFailures.isEmpty)
    }

    @Test func theSpaceSaysWhatRunsAndTakesNoSecondActionMeanwhile() async throws {
        let rig = try Rig(config: Self.config)
        let store = await makeStore(rig)
        await rig.hooks.setDuration(.milliseconds(300))
        var seen: [String?] = []
        store.observe { spaces in seen.append(spaces.first { $0.space == "Voltopia" }?.running) }

        async let first = store.runAction("Tests", in: "Voltopia")
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.spaces.first { $0.space == "Voltopia" }?.running == "Tests")
        #expect(store.runningActions == ["Voltopia": "Tests"])
        let second = await store.runAction("Pull", in: "Voltopia")
        #expect(second.problem?.code == SpaceProblem.Code.actionRunning.rawValue)
        #expect(second.problem?.action == "Tests")
        // Another space is not held up, and neither is a toggle of this one.
        #expect(await store.runAction("Pull", in: "phpMyFAQ").ok)
        #expect(await first.ok)
        #expect(store.spaces.first { $0.space == "Voltopia" }?.running == nil)
        #expect(seen.first == "Tests")
        #expect(seen.last == .some(nil))
        #expect(await rig.hooks.runs.map(\.command) == ["make test", "git pull"])
    }

    @Test func onlyAnActionTheListShowsIsRun() async throws {
        let rig = try Rig(config: Self.config)
        let config = Self.config
        // Voltopia is hidden: nothing of it is offered, so nothing of it runs.
        let store = SpaceStore(controller: rig.controller, arrange: {
            SpaceStatus.arranged(
                $0, hidden: { $0 == "Voltopia" }, activeFirst: false,
                actions: { config.actions(for: $0).map(\.name) }
            )
        })
        await store.refresh()
        #expect(await store.runAction("Tests", in: "Voltopia").problem?.code == "unknown_space")
        #expect(await store.runAction("Tests", in: "phpMyFAQ").problem?.code == "unknown_action")
        #expect(await rig.hooks.runs.isEmpty)
    }
}

@Suite struct SpaceOrderFileTests {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "kelpie-\(UUID().uuidString)/spaces.json")

    @Test func writesAndRemovesPinnedAndOrder() throws {
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(pinned: true, order: 2), for: "A")
        #expect(try file.current().isPinned("A"))
        #expect(try file.current().order(for: "A") == 2)
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(text.contains(#""order" : 2"#) && text.contains(#""pinned" : true"#))

        try file.setEntry(.init(pinned: false, order: 0), for: "A")
        #expect(try file.current().isPinned("A") == false)
        #expect(try file.current().order(for: "A") == 0)
        // Nothing left: the entry goes.
        try file.setEntry(.init(), for: "A")
        #expect(try file.current().entries["A"] == nil)
    }
}

@Suite struct SpaceActionFileTests {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "kelpie-\(UUID().uuidString)/spaces.json")

    @Test func writesAndRemovesActionsAndKeepsThoseOfOtherEntries() throws {
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"defaults":{"actions":[{"name":"Pull","run":"git pull"}]},"A":{"agent":"claude"}}"#.utf8).write(to: url)
        let file = SpacesConfigFile(url: url)

        try file.setEntry(
            .init(agent: "claude", actions: [SpaceAction(name: "Tests", run: "make test"), SpaceAction(name: "", run: "x")]),
            for: "A"
        )
        #expect(try file.current().actions(for: "A") == [
            SpaceAction(name: "Pull", run: "git pull"), SpaceAction(name: "Tests", run: "make test"),
        ])
        #expect(try file.current().entries["A"]?.actions == [SpaceAction(name: "Tests", run: "make test")])

        // "tab" is written only where it is set.
        try file.setEntry(.init(agent: "claude", actions: [
            SpaceAction(name: "Tests", run: "make test"), SpaceAction(name: "Dev", run: "npm run dev", tab: true),
        ]), for: "A")
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(text.components(separatedBy: #""tab" : true"#).count == 2)
        #expect(try file.current().entries["A"]?.actions?.map(\.isTyped) == [false, true])

        try file.setEntry(.init(agent: "claude"), for: "A")
        #expect(try file.current().entries["A"]?.actions == nil)
        #expect(try file.current().actions(for: "A").map(\.name) == ["Pull"])
    }

    @Test func writesAndRemovesAShortcut() throws {
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = SpacesConfigFile(url: url)
        let shortcut = KeyShortcut(keyCode: 40, modifiers: [.control, .option], key: "K")
        try file.setEntry(.init(agent: "claude", shortcut: shortcut), for: "A")
        #expect(try file.current().shortcut(for: "A") == shortcut)
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(text.contains(#""keyCode" : 40"#) && text.contains(#""modifiers" : 3"#))

        try file.setEntry(.init(agent: "claude"), for: "A")
        #expect(try file.current().shortcut(for: "A") == nil)
        #expect(try file.current().agentCommand(for: "A") == "claude")
    }
}
