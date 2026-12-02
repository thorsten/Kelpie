import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

/// The fixture from SPEC.md 2.2 plus Voltopia with two free shells.
let listFixture = Data(#"""
{"hidden_finished":0,"terminals":[
 {"address":"t1","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","status":"idle","turn":139,"where":"phpMyFAQ / 1"},
 {"address":"t2","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ-4.1","state":"live","status":"idle","turn":49,"where":"phpMyFAQ-4.1 / 1"},
 {"address":"t3","agent":"zsh","cwd":"/Users/thorsten/htdocs/www.phpmyfaq.de","state":"live","turn":11,"where":"www.phpmyfaq.de / 1"},
 {"address":"t9b","agent":"zsh","cwd":"/Users/thorsten/htdocs/Voltopia/sub","state":"live","turn":0,"where":"Voltopia / 2"},
 {"address":"t9","agent":"zsh","cwd":"/Users/thorsten/htdocs/Voltopia","state":"live","turn":0,"where":"Voltopia / 1"},
 {"address":"t12","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":6,"where":"phpMyFAQ / 3"},
 {"address":"t1h","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":11,"where":"phpMyFAQ / 2"}
]}
"""#.utf8)

struct Rig {
    let hc: FakeHcClient
    let hooks = FakeHookRunner()
    let controller: SpaceController

    init(config: SpacesConfig = SpacesConfig(), fallbackAgent: String = SpacesConfig.builtInAgent) throws {
        let hc = try FakeHcClient(listOutput: listFixture)
        self.hc = hc
        controller = SpaceController(hc: hc, hooks: hooks, config: { config }, fallbackAgent: { fallbackAgent })
    }
}

@Suite struct SpaceControllerUpTests {
    @Test func picksTheFreeShellWithTheLowestTabAndSendsExactlyTheAgentCommand() async throws {
        let rig = try Rig()
        let message = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hc.actions == [.send("t9", "sandbox run claude")])
        #expect(message == "started 'sandbox run claude' in t9")
    }

    @Test func skipsTabsThatRunAnAgent() async throws {
        let rig = try Rig()
        await rig.hc.setTerminals([
            HcTerminal(address: "a", agent: "claude-code", status: "idle", where: "S / 1"),
            HcTerminal(address: "c", agent: "zsh", where: "S / 3"),
            HcTerminal(address: "b", agent: "zsh", where: "S / 2"),
        ])
        // An agent runs, so `up` does nothing; the free-shell rule is checked on the model.
        #expect(try await rig.controller.spaces()[0].firstFreeShell?.address == "b")
    }

    @Test func withARunningAgentSendsNothing() async throws {
        let rig = try Rig()
        let message = try await rig.controller.up(space: "phpMyFAQ")
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.hooks.runs.isEmpty)
        #expect(message == "agent already runs in t1")
    }

    @Test func usesTheConfiguredAgentCommand() async throws {
        let config = SpacesConfig(entries: ["defaults": .init(agent: "claude"), "Voltopia": .init(agent: "sandbox run claude --x")])
        let rig = try Rig(config: config)
        _ = try await rig.controller.up(space: "Voltopia")
        _ = try await rig.controller.up(space: "www.phpmyfaq.de")
        #expect(await rig.hc.actions == [.send("t9", "sandbox run claude --x"), .send("t3", "claude")])
    }

    @Test func usesTheFallbackFromTheSettings() async throws {
        let rig = try Rig(fallbackAgent: "claude --resume")
        _ = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hc.actions == [.send("t9", "claude --resume")])
    }

    @Test func runsTheUpHookFirstInTheFolderOfTheLowestTab() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["Voltopia": .init(up: "docker compose up -d")]))
        _ = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hooks.runs == [.init(command: "docker compose up -d", cwd: "/Users/thorsten/htdocs/Voltopia")])
        #expect(await rig.hc.actions == [.send("t9", "sandbox run claude")])
    }

    @Test func agentNoneRunsTheHookAndSendsNothing() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["Voltopia": .init(agent: "none", up: "make up")]))
        let message = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hooks.runs.map(\.command) == ["make up"])
        #expect(await rig.hc.actions.isEmpty)
        #expect(message == "no agent configured for 'Voltopia'")
    }

    @Test func aFailingUpHookStartsNoAgent() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["Voltopia": .init(up: "false")]))
        await rig.hooks.setFailure(HookError(command: "false", reason: "exit code 1"))
        await #expect(throws: HookError.self) { try await rig.controller.up(space: "Voltopia") }
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func skipsAShellThatRunsAProgram() async throws {
        let rig = try Rig()
        await rig.hc.setOccupiedShells(["t9"])
        let message = try await rig.controller.up(space: "Voltopia")
        #expect(await rig.hc.actions == [.send("t9b", "sandbox run claude")])
        #expect(message == "started 'sandbox run claude' in t9b")
    }

    @Test func failsWhenEveryShellRunsAProgram() async throws {
        let rig = try Rig()
        await rig.hc.setOccupiedShells(["t9", "t9b"])
        await #expect(throws: SpaceError.noFreeShell("Voltopia")) { try await rig.controller.up(space: "Voltopia") }
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func detailFromTheRealHcGet() throws {
        let atPrompt = #"{"address":"t9","argv":["/bin/zsh","-l"],"foreground":{"argv":["/bin/zsh","-l"],"cwd":"/x","name":"zsh","pid":11163},"pid":11163,"status":null}"#
        let sleeping = #"{"address":"t9","argv":["/bin/zsh","-l"],"foreground":{"argv":["sleep","60"],"cwd":"/x","name":"sleep","pid":41282},"pid":11163,"status":null}"#
        let decoder = JSONDecoder()
        #expect(try decoder.decode(HcTerminalDetail.self, from: Data(atPrompt.utf8)).isAtPrompt)
        #expect(try decoder.decode(HcTerminalDetail.self, from: Data(sleeping.utf8)).isAtPrompt == false)
        #expect(HcTerminalDetail(address: "t", pid: nil, foreground: nil).isAtPrompt == false)
    }

    @Test func anUnknownSpaceFails() async throws {
        let rig = try Rig()
        await #expect(throws: SpaceError.unknownSpace("Nowhere")) { try await rig.controller.up(space: "Nowhere") }
        #expect(await rig.hc.actions.isEmpty)
    }
}

@Suite struct SpaceControllerDownTests {
    @Test func onIdleSendsOnlyExit() async throws {
        let rig = try Rig()
        let message = try await rig.controller.down(space: "phpMyFAQ")
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
        #expect(message == "sent '/exit' to t1")
    }

    @Test func onDoneSendsOnlyExit() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("done", of: "t1")
        _ = try await rig.controller.down(space: "phpMyFAQ")
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
    }

    @Test(arguments: ["working", "blocked", "error", "new-word"])
    func onAnyOtherStatusInterruptsWaitsThenExits(status: String) async throws {
        let rig = try Rig()
        await rig.hc.setStatus(status, of: "t1")
        _ = try await rig.controller.down(space: "phpMyFAQ")
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1"), .send("t1", "/exit")])
    }

    @Test func stopsEveryAgentOfTheSpaceAndLeavesShellsAlone() async throws {
        let rig = try Rig()
        await rig.hc.setTerminals([
            HcTerminal(address: "a", agent: "claude-code", status: "working", where: "S / 1"),
            HcTerminal(address: "b", agent: "zsh", where: "S / 2"),
            HcTerminal(address: "c", agent: "claude-code", status: "idle", where: "S / 3"),
            HcTerminal(address: "x", agent: "claude-code", status: "idle", where: "Other / 1"),
        ])
        _ = try await rig.controller.down(space: "S")
        #expect(await rig.hc.actions == [.interrupt("a"), .wait("a"), .send("a", "/exit"), .send("c", "/exit")])
    }

    @Test func doesNotSendExitWhenTheWaitDidNotEnd() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["phpMyFAQ": .init(down: "docker compose down")]))
        await rig.hc.setStatus("working", of: "t1")
        await rig.hc.setNeverEnding(["t1"])
        await #expect(throws: SpaceError.self) { try await rig.controller.down(space: "phpMyFAQ") }
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1")])
        #expect(await rig.hooks.runs.isEmpty)
    }

    @Test func reportsWhenHcRefusesTheSend() async throws {
        let rig = try Rig()
        await rig.hc.setSendError(.failed(command: "send", exitCode: 9, kind: "blocked", message: "t1 is blocked"), for: "t1")
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: true)
        #expect(outcome.ok == false)
        #expect(outcome.message.contains("t1 is blocked"))
        // The same for the user: which agent, and why, in both languages.
        #expect(outcome.problem?.code == "partial")
        #expect(outcome.problem?.parts?.map(\.code) == ["hc_blocked"])
        #expect(outcome.text(.de) == "Nicht vollständig beendet. t1: Der Agent ist blockiert und nimmt keine Eingabe an.")
        #expect(outcome.text(.en) == "Not stopped completely. t1: The agent is blocked and takes no input.")
    }

    @Test func saysWhichAgentKeptWorking() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("working", of: "t1")
        await rig.hc.setNeverEnding(["t1"])
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: true)
        #expect(outcome.message == "'phpMyFAQ' was not stopped completely: t1: t1 is still working after the interrupt; '/exit' was not sent")
        #expect(outcome.text(.de) == "Nicht vollständig beendet. t1: Der Agent arbeitet nach dem Unterbrechen weiter und wurde nicht beendet.")
    }

    @Test func runsTheDownHookAfterTheAgents() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["phpMyFAQ": .init(down: "docker compose down")]))
        _ = try await rig.controller.down(space: "phpMyFAQ")
        #expect(await rig.hooks.runs == [.init(command: "docker compose down", cwd: "/Users/thorsten/htdocs/phpMyFAQ")])
    }
}

@Suite struct SpaceControllerToggleTests {
    @Test func startsASpaceThatIsOff() async throws {
        let rig = try Rig()
        let outcome = await rig.controller.toggle(space: "Voltopia", force: false)
        #expect(outcome == ToggleOutcome(ok: true, message: "started 'sandbox run claude' in t9"))
        #expect(try await rig.controller.spaces().first { $0.name == "Voltopia" }?.state == .idle)
    }

    @Test func stopsASpaceThatIsIdle() async throws {
        let rig = try Rig()
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: false)
        #expect(outcome.ok)
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
        #expect(try await rig.controller.spaces().first { $0.name == "phpMyFAQ" }?.state == .off)
    }

    @Test func rejectsAnUnknownSpace() async throws {
        let rig = try Rig()
        let outcome = await rig.controller.toggle(space: "; rm -rf ~", force: true)
        #expect(outcome.ok == false)
        #expect(outcome.message == "unknown space '; rm -rf ~'")
        #expect(outcome.text(.de) == "Diesen Space gibt es nicht mehr.")
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.hooks.runs.isEmpty)
    }

    @Test func rejectsBusyWithoutForce() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("working", of: "t1")
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: false)
        #expect(outcome.ok == false)
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func rejectsBlockedWithoutForceAndSaysWhy() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("blocked", of: "t1")
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: false)
        #expect(outcome.ok == false)
        #expect(outcome.message == "'phpMyFAQ' waits for an answer; confirm to stop it anyway")
        #expect(outcome.problem?.code == "blocked")
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func stopsBusyWithForce() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("working", of: "t1")
        let outcome = await rig.controller.toggle(space: "phpMyFAQ", force: true)
        #expect(outcome.ok)
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1"), .send("t1", "/exit")])
    }

    @Test func stopNeverStartsAnAgent() async throws {
        let rig = try Rig()
        // The agent is long gone when the button in the notification is pressed.
        let outcome = await rig.controller.stop(space: "Voltopia", interrupting: [.blocked])
        #expect(outcome == ToggleOutcome(ok: true, message: "no agent runs in 'Voltopia'"))
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.hooks.runs.isEmpty)
        let unknown = await rig.controller.stop(space: "nope", interrupting: [.blocked])
        #expect(unknown.problem?.code == "unknown_space")
    }

    @Test func stopInterruptsOnlyInTheStatesItWasAllowedFor() async throws {
        let rig = try Rig()
        // "Stop agent" on a "needs you" notification: fine while it is still blocked.
        await rig.hc.setStatus("blocked", of: "t1")
        #expect(await rig.controller.stop(space: "phpMyFAQ", interrupting: []).problem?.code == "blocked")
        #expect(await rig.hc.actions.isEmpty)
        let stopped = await rig.controller.stop(space: "phpMyFAQ", interrupting: [.blocked])
        #expect(stopped.ok)
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1"), .send("t1", "/exit")])

        // Answered in the meantime and working again: the old button must not end that.
        await rig.hc.setStatus("working", of: "t2")
        let refused = await rig.controller.stop(space: "phpMyFAQ-4.1", interrupting: [.blocked])
        #expect(refused.problem?.code == "busy")
        #expect(await rig.hc.actions.count == 3)

        // An idle agent needs no interrupt.
        await rig.hc.setStatus("done", of: "t2")
        #expect(await rig.controller.stop(space: "phpMyFAQ-4.1", interrupting: []).ok)
        #expect(await rig.hc.actions.last == .send("t2", "/exit"))
    }

    @Test func interruptLeavesTheAgentRunning() async throws {
        let rig = try Rig(config: SpacesConfig(entries: ["phpMyFAQ": .init(down: "docker compose down")]))
        await rig.hc.setStatus("working", of: "t1")
        let outcome = await rig.controller.interrupt(space: "phpMyFAQ")
        #expect(outcome == ToggleOutcome(ok: true, message: "interrupted t1"))
        // No `/exit`, and the hook that tears things down does not run.
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1")])
        #expect(await rig.hooks.runs.isEmpty)
        #expect(try await rig.controller.spaces().first { $0.name == "phpMyFAQ" }?.state == .idle)
    }

    @Test func interruptTouchesOnlyAgentsThatWork() async throws {
        let rig = try Rig()
        // Idle: nothing to interrupt.
        #expect(await rig.controller.interrupt(space: "phpMyFAQ") == ToggleOutcome(ok: true, message: "no agent works in 'phpMyFAQ'"))
        // Waiting for a person: an interrupt would cancel the open question.
        await rig.hc.setStatus("blocked", of: "t1")
        #expect(await rig.controller.interrupt(space: "phpMyFAQ").ok)
        // No agent at all, and a space that does not exist.
        #expect(await rig.controller.interrupt(space: "Voltopia").ok)
        #expect(await rig.controller.interrupt(space: "nope").problem?.code == "unknown_space")
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func saysWhenAnAgentKeepsWorkingAfterTheInterrupt() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("working", of: "t1")
        await rig.hc.setNeverEnding(["t1"])
        let outcome = await rig.controller.interrupt(space: "phpMyFAQ")
        #expect(outcome.ok == false)
        #expect(outcome.message == "not every agent in 'phpMyFAQ' was interrupted: t1: t1 is still working after the interrupt")
        #expect(outcome.text(.de) == "Nicht alle Agenten unterbrochen. t1: Der Agent arbeitet nach dem Unterbrechen weiter.")
        #expect(outcome.text(.en) == "Not every agent was interrupted. t1: The agent kept working after the interrupt.")
        #expect(await rig.hc.actions == [.interrupt("t1"), .wait("t1")])
    }

    @Test func restartStopsThenStartsWithBothHooks() async throws {
        let rig = try Rig(config: SpacesConfig(entries: [
            "phpMyFAQ": .init(up: "docker compose up -d", down: "docker compose down"),
        ]))
        let outcome = await rig.controller.restart(space: "phpMyFAQ", force: false)
        #expect(outcome == ToggleOutcome(ok: true, message: "sent '/exit' to t1; started 'sandbox run claude' in t1"))
        #expect(await rig.hc.actions == [.send("t1", "/exit"), .send("t1", "sandbox run claude")])
        #expect(await rig.hooks.runs.map(\.command) == ["docker compose down", "docker compose up -d"])
        #expect(try await rig.controller.spaces().first { $0.name == "phpMyFAQ" }?.state == .idle)
    }

    @Test func restartAsksLikeAStopAndInterruptsWithForce() async throws {
        let rig = try Rig()
        await rig.hc.setStatus("working", of: "t1")
        #expect(await rig.controller.restart(space: "phpMyFAQ", force: false).problem?.code == "busy")
        #expect(await rig.hc.actions.isEmpty)
        #expect(await rig.controller.restart(space: "phpMyFAQ", force: true).ok)
        #expect(await rig.hc.actions == [
            .interrupt("t1"), .wait("t1"), .send("t1", "/exit"), .send("t1", "sandbox run claude"),
        ])
        // A space without an agent is simply started; an unknown one is refused.
        #expect(await rig.controller.restart(space: "Voltopia", force: false).message == "started 'sandbox run claude' in t9")
        #expect(await rig.controller.restart(space: "nope", force: true).problem?.code == "unknown_space")
    }

    @Test func restartDoesNotStartWhenNoShellComesBackToItsPrompt() async throws {
        let hc = try FakeHcClient(listOutput: listFixture)
        let controller = SpaceController(
            hc: hc, hooks: FakeHookRunner(),
            restartPoll: .milliseconds(10), restartTimeout: .milliseconds(80)
        )
        // Whatever ran in the tabs keeps running: none of them reaches the prompt.
        await hc.setOccupiedShells(["t1", "t12", "t1h"])
        let outcome = await controller.restart(space: "phpMyFAQ", force: false)
        #expect(outcome.ok == false)
        #expect(outcome.problem?.code == "restart_no_prompt")
        #expect(outcome.text(.de) == "Der Space wurde beendet, aber kein Shell-Tab ist frei geworden. Der Agent wurde nicht neu gestartet.")
        // Stopped, and nothing typed into a shell that is busy.
        #expect(await hc.actions == [.send("t1", "/exit")])
    }

    @Test func restartDoesNotStartWhenTheStopFailed() async throws {
        let rig = try Rig()
        await rig.hc.setSendError(.failed(command: "send", exitCode: 9, kind: "blocked", message: "t1 is blocked"), for: "t1")
        let outcome = await rig.controller.restart(space: "phpMyFAQ", force: false)
        #expect(outcome.problem?.code == "partial")
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
    }

    @Test func anInvalidConfigurationTogglesNothing() async throws {
        let hc = try FakeHcClient(listOutput: listFixture)
        let controller = SpaceController(hc: hc, hooks: FakeHookRunner(), config: {
            throw SpacesConfigError.invalidFile("unexpected end of file")
        })
        for space in ["Voltopia", "phpMyFAQ"] {
            let outcome = await controller.toggle(space: space, force: false)
            #expect(outcome.ok == false)
            #expect(outcome.message.contains("spaces.json"))
            #expect(outcome.text(.de) == "spaces.json ist nicht gültig: unexpected end of file")
        }
        #expect(await hc.actions.isEmpty)
    }

    @Test func reportsAFailingHcLs() async throws {
        let rig = try Rig()
        await rig.hc.setListError(.notRunnable(path: "/nope/hc", reason: "no such file"))
        let outcome = await rig.controller.toggle(space: "Voltopia", force: false)
        #expect(outcome.ok == false)
        #expect(outcome.message.contains("/nope/hc"))
        #expect(outcome.text(.en) == "hc cannot be started (/nope/hc).")
    }

    @Test func putsEveryKnownErrorIntoWords() {
        func text(_ error: any Error, _ language: Language = .de) -> String? {
            SpaceProblem(error)?.text(language)
        }
        #expect(text(SpaceError.noFreeShell("A")) == "Kein freier Shell-Tab: In jedem läuft ein Programm.")
        #expect(text(SpaceError.inProgress("A")) == "Der Space wird gerade schon geschaltet.")
        #expect(text(SpaceError.busy("A"), .en) == "The agent is still working. Confirm to stop it.")
        #expect(text(HcError.failed(command: "send", exitCode: 3, kind: "not_found", message: "no terminal \"t9\""))
            == "Das Terminal gibt es nicht mehr.")
        #expect(text(HcError.failed(command: "send", exitCode: 1, kind: nil, message: "boom"))
            == "hc meldet einen Fehler: boom")
        #expect(text(HcError.timedOut(command: "ls", seconds: 20)) == "hc hat nicht rechtzeitig geantwortet (hc ls).")
        #expect(text(HcError.unexpectedOutput(command: "get", reason: "x"), .en)
            == "hc printed something unexpected (hc get).")
        #expect(text(HookError(command: "docker compose up -d", reason: "no such service"))
            == "Der Hook „docker compose up -d“ ist fehlgeschlagen: no such service")
        #expect(text(HookError(command: "make up", reason: "no result within 300 s", timeoutSeconds: 300), .en)
            == "The hook 'make up' gave no result within 300 s.")
        // An error Kelpie has no words for stays what it is.
        #expect(SpaceProblem(CancellationError()) == nil)
    }

    /// The protocol has no way to end a program or remove a terminal, so no path can.
    @Test func theClientCannotKillOrRemove() async throws {
        let rig = try Rig()
        for space in ["Voltopia", "phpMyFAQ", "phpMyFAQ-4.1", "www.phpmyfaq.de"] {
            _ = await rig.controller.toggle(space: space, force: true)
            _ = await rig.controller.toggle(space: space, force: true)
        }
        for call in await rig.hc.calls {
            switch call {
            case .version, .list, .get, .interrupt, .wait: break
            case let .send(_, text): #expect(["sandbox run claude", "/exit"].contains(text))
            }
        }
    }
}

@Suite struct SpaceDetailTests {
    @Test func addsTextReasonAndProgressFromHcGet() async throws {
        let rig = try Rig()
        await rig.hc.setStatusDetail(.init(state: "blocked", msg: "May I run rm?", kind: "permission"), of: "t1")
        await rig.hc.setStatusDetail(.init(state: "working", msg: "Running tests", progress: 40), of: "t2")
        let spaces = try await rig.controller.spacesWithDetails()
        let first = try #require(spaces.first { $0.name == "phpMyFAQ" })
        let second = try #require(spaces.first { $0.name == "phpMyFAQ-4.1" })
        #expect(first.state == .blocked)
        #expect(first.status.detail == "May I run rm?")
        #expect(first.status.agents == [
            AgentStatus(address: "t1", agent: "claude-code", status: "blocked", msg: "May I run rm?", kind: "permission", tab: 1),
        ])
        #expect(second.state == .busy)
        #expect(second.status.agents[0].progress == 40)
        // Only agents are asked, never the shells.
        #expect(await rig.hc.calls.filter { $0 != .list } == [.get("t1"), .get("t2")])
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func ignoresTextFromAnotherStateThanTheListed() async throws {
        let rig = try Rig()
        // `hc ls` said idle; by the time of `hc get` the agent works on something.
        await rig.hc.setStatusDetail(.init(state: "working", msg: "Too late"), of: "t1")
        await rig.hc.setStatus("idle", of: "t1")
        let space = try #require(try await rig.controller.spacesWithDetails().first { $0.name == "phpMyFAQ" })
        #expect(space.state == .idle)
        #expect(space.status.agents[0].msg == nil)
    }

    @Test func cutsVeryLongText() async throws {
        let rig = try Rig()
        await rig.hc.setStatusDetail(.init(state: "working", msg: String(repeating: "a", count: 5000)), of: "t1")
        let space = try #require(try await rig.controller.spacesWithDetails().first { $0.name == "phpMyFAQ" })
        #expect(space.status.agents[0].msg?.count == SpaceController.maxMessageLength)
    }

    @Test func readsTheVersionFromWhatHcPrints() async throws {
        #expect(HcVersion.parse("hc 0.1.22\n") == "0.1.22")
        #expect(HcVersion.parse("hc 0.2.0-beta.1 (abc123)\nmore\n") == "0.2.0-beta.1")
        #expect(HcVersion.parse("0.1.23") == "0.1.23")
        #expect(HcVersion.parse("") == nil)
        #expect(HcVersion.parse("hc: unknown option\n") == nil)
        #expect(HcVersion.isTested("0.1.22"))
        #expect(HcVersion.isTested("0.1.23"))
        #expect(HcVersion.isTested("0.1.24") == false)
        #expect(HcVersion.testedList == "0.1.22, 0.1.23")

        let rig = try Rig()
        #expect(HcVersion.isTested(try await rig.hc.version()))
        await rig.hc.setReportedVersion("0.2.0")
        #expect(try await rig.hc.version() == "0.2.0")
        // Asking for the version changes nothing.
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func aShortcutNeedsAModifierAndSurvivesTheSettingsStore() {
        let shortcut = KeyShortcut(keyCode: 40, modifiers: [.control, .option], key: "K")
        #expect(shortcut.display == "⌃⌥K")
        #expect(shortcut.isUsable)
        // controlKey | optionKey, as Carbon counts them.
        #expect(shortcut.carbonModifiers == 0x1800)
        #expect(KeyShortcut(keyCode: 40, modifiers: [.control, .option, .shift, .command], key: "K").display == "⌃⌥⇧⌘K")
        #expect(KeyShortcut(keyCode: 40, modifiers: [.command, .shift], key: "K").carbonModifiers == 0x0300)
        #expect(KeyShortcut(keyCode: 40, modifiers: [], key: "K").isUsable == false)
        #expect(KeyShortcut(keyCode: 40, modifiers: [.shift], key: "K").isUsable == false)

        #expect(KeyShortcut(stored: shortcut.stored) == shortcut)
        #expect(KeyShortcut(stored: nil) == nil)
        #expect(KeyShortcut(stored: "") == nil)
        #expect(KeyShortcut(stored: "not json") == nil)
        // A stored shortcut without a modifier is not taken either.
        #expect(KeyShortcut(stored: KeyShortcut(keyCode: 40, modifiers: [.shift], key: "K").stored) == nil)

        #expect(KeyShortcut.keyLabel(keyCode: 40, characters: "k") == "K")
        #expect(KeyShortcut.keyLabel(keyCode: 96, characters: "\u{F708}") == "F5")
        #expect(KeyShortcut.keyLabel(keyCode: 49, characters: " ") == "␣")
        #expect(KeyShortcut.keyLabel(keyCode: 36, characters: "\r") == "↩")
        #expect(KeyShortcut.keyLabel(keyCode: 27, characters: "ß") == "SS")
        // A function key without a name here, and a key that types nothing.
        #expect(KeyShortcut.keyLabel(keyCode: 105, characters: "\u{F710}") == nil)
        #expect(KeyShortcut.keyLabel(keyCode: 999, characters: nil) == nil)
    }

    @Test func decodesTheStatusOfTheRealHcGet() throws {
        let json = #"{"address":"t1j","foreground":{"argv":["claude"],"cwd":"/x","name":"2.1.332","pid":22072},"pid":14003,"status":{"app":"claude-code","msg":"Inspecting terminal details","state":"working"}}"#
        let detail = try JSONDecoder().decode(HcTerminalDetail.self, from: Data(json.utf8))
        #expect(detail.status == .init(state: "working", msg: "Inspecting terminal details"))
        let shell = #"{"address":"t9","foreground":{"argv":["/bin/zsh","-l"],"cwd":"/x","name":"zsh","pid":1},"pid":1,"status":null}"#
        #expect(try JSONDecoder().decode(HcTerminalDetail.self, from: Data(shell.utf8)).status == nil)
        // Since when: only newer output was looked at for this field.
        #expect(detail.statusMs == nil)
        let timed = #"{"address":"t1","foreground":{"argv":["claude"],"cwd":"/x","name":"2.1.332","pid":12549},"pid":11139,"status":{"app":"claude-code","state":"done"},"status_ms":1795952416476,"turn":142}"#
        #expect(try JSONDecoder().decode(HcTerminalDetail.self, from: Data(timed.utf8)).statusMs == 1_795_952_416_476)
        let never = #"{"address":"t9","pid":1,"status":null,"status_ms":null}"#
        #expect(try JSONDecoder().decode(HcTerminalDetail.self, from: Data(never.utf8)).statusMs == nil)
    }

    @Test func takesSinceWhenFromHcGet() async throws {
        let rig = try Rig()
        await rig.hc.setStatusTime(1_795_952_416_476, of: "t1")
        // t2's time belongs to another status word than the one `hc ls` listed.
        await rig.hc.setStatusDetail(.init(state: "working"), of: "t2")
        await rig.hc.setStatus("idle", of: "t2")
        await rig.hc.setStatusTime(1_795_960_000_000, of: "t2")
        let spaces = try await rig.controller.spacesWithDetails()
        #expect(spaces.first { $0.name == "phpMyFAQ" }?.status.since == 1_795_952_416)
        #expect(spaces.first { $0.name == "phpMyFAQ-4.1" }?.status.since == nil)
        #expect(spaces.first { $0.name == "Voltopia" }?.status.since == nil)
    }
}

@Suite struct HcEventLineTests {
    @Test func parsesTheLinesSeenOnTheMac() {
        #expect(HcEventLine.parse(#"{"channel":null,"seq":849,"terminals":[]}"#) == .snapshot)
        #expect(HcEventLine.parse(#"{"jsonrpc":"2.0","method":"event","params":{"data":{"reported":true,"status":{"app":"claude-code","state":"working"}},"seq":852,"terminal":"t1j","type":"status"}}"#) == .event(type: "status", terminal: "t1j"))
        #expect(HcEventLine.parse(#"{"jsonrpc":"2.0","method":"heartbeat","params":{"seq":853}}"#) == .heartbeat)
        #expect(HcEventLine.parse("garbage") == .other)
        #expect(HcEventLine.parse(#"{"jsonrpc":"2.0","method":"later"}"#) == .other)
    }

    @Test func onlyRelevantLinesTriggerARefresh() {
        #expect(HcEventLine.snapshot.triggersRefresh)
        #expect(HcEventLine.missed.triggersRefresh)
        #expect(HcEventLine.event(type: "status", terminal: "t1").triggersRefresh)
        #expect(HcEventLine.event(type: "created", terminal: "t1").triggersRefresh)
        #expect(HcEventLine.event(type: "title", terminal: "t1").triggersRefresh == false)
        #expect(HcEventLine.event(type: "size", terminal: "t1").triggersRefresh == false)
        #expect(HcEventLine.heartbeat.triggersRefresh == false)
    }
}

@Suite @MainActor struct SpaceStoreTests {
    @Test func publishesTheListAndOnlyChanges() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller)
        var published: [[SpaceStatus]] = []
        store.observe { published.append($0) }
        await store.refresh()
        await store.refresh()
        #expect(published.count == 1)
        #expect(store.spaces.map(\.space) == ["phpMyFAQ", "phpMyFAQ-4.1", "Voltopia", "www.phpmyfaq.de"])
        await rig.hc.setStatus("working", of: "t2")
        await store.refresh()
        #expect(published.count == 2)
        #expect(store.spaces[1].state == .busy)
    }

    @Test func toggleRefreshesAndReportsTheOutcome() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller)
        await store.refresh()
        let outcome = await store.toggle("Voltopia", force: false)
        #expect(outcome.ok)
        #expect(store.spaces.first { $0.space == "Voltopia" }?.state == .idle)
        #expect(store.toggling.isEmpty)
    }

    @Test func arrangesWhatIsShownButKeepsEveryNameForTheSettings() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller, arrange: { spaces in
            SpaceStatus.arranged(spaces, hidden: { $0 == "phpMyFAQ-4.1" }, activeFirst: true)
        })
        await store.refresh()
        // phpMyFAQ is idle and comes first; the hidden one is gone; the rest is off.
        #expect(store.spaces.map(\.space) == ["phpMyFAQ", "Voltopia", "www.phpmyfaq.de"])
        #expect(store.allSpaceNames == ["phpMyFAQ", "phpMyFAQ-4.1", "Voltopia", "www.phpmyfaq.de"])

        _ = await store.toggle("Voltopia", force: false)
        #expect(store.spaces.map(\.space) == ["phpMyFAQ", "Voltopia", "www.phpmyfaq.de"])
        await rig.hc.setStatus("working", of: "t9")
        await store.refresh()
        #expect(store.spaces.map(\.space) == ["Voltopia", "phpMyFAQ", "www.phpmyfaq.de"])
    }

    @Test func stampsWhenASpaceEnteredItsState() async throws {
        let rig = try Rig()
        let clock = TestClock(1_000)
        let store = SpaceStore(controller: rig.controller, now: { clock.date })
        func since(_ name: String) -> Int? { store.spaces.first { $0.space == name }?.since }

        // hc does not say since when; what is there at the start has no time.
        await store.refresh()
        #expect(store.spaces.allSatisfy { $0.since == nil })

        clock.set(1_060)
        await rig.hc.setStatus("working", of: "t2")
        await store.refresh()
        #expect(since("phpMyFAQ-4.1") == 1_060)
        #expect(since("phpMyFAQ") == nil)

        // The same state later keeps its time, whatever else changes.
        clock.set(1_200)
        await rig.hc.setStatusDetail(.init(state: "working", msg: "Running tests"), of: "t2")
        await store.refresh()
        #expect(since("phpMyFAQ-4.1") == 1_060)

        clock.set(1_500)
        await rig.hc.setStatus("blocked", of: "t2")
        await store.refresh()
        #expect(since("phpMyFAQ-4.1") == 1_500)
    }

    @Test func prefersTheTimeHcGivesAndKeepsItWhileTheStateStays() async throws {
        let rig = try Rig()
        let clock = TestClock(5_000)
        let store = SpaceStore(controller: rig.controller, now: { clock.date })
        func since(_ name: String) -> Int? { store.spaces.first { $0.space == name }?.since }

        // Known from hc right after the start, although nobody saw the change.
        await rig.hc.setStatusTime(1_000_000, of: "t1")
        await store.refresh()
        #expect(since("phpMyFAQ") == 1_000)
        #expect(since("phpMyFAQ-4.1") == nil)

        // A change takes hc's time, not the moment the Mac noticed.
        clock.set(5_100)
        await rig.hc.setStatus("working", of: "t1")
        await rig.hc.setStatusTime(5_090_000, of: "t1")
        await store.refresh()
        #expect(since("phpMyFAQ") == 5_090)

        // Same state, and hc has no time this round: the known one stays.
        clock.set(5_200)
        await rig.hc.setStatusTime(nil, of: "t1")
        await store.refresh()
        #expect(since("phpMyFAQ") == 5_090)

        // A time that turns up later fills in what was unknown.
        await rig.hc.setStatusTime(4_000_000, of: "t2")
        await store.refresh()
        #expect(since("phpMyFAQ-4.1") == 4_000)
    }

    @Test func keepsTheOutputOfAFailedHookUntilTheSpaceTogglesOrItIsDismissed() async throws {
        let rig = try Rig(config: SpacesConfig(entries: [
            "Voltopia": .init(up: "docker compose up -d"), "phpMyFAQ": .init(down: "make down"),
        ]))
        let clock = TestClock(7_000)
        let store = SpaceStore(controller: rig.controller, now: { clock.date })
        await store.refresh()
        let lines = ["Container db  Starting", "Error: port is already allocated"]
        await rig.hooks.setFailure(HookError(command: "docker compose up -d", reason: lines[1], output: lines))

        let failed = await store.toggle("Voltopia", force: false)
        #expect(failed.ok == false)
        #expect(store.hookFailures == [HookFailure(
            space: "Voltopia", command: "docker compose up -d", output: lines,
            date: Date(timeIntervalSince1970: 7_000)
        )])
        // The output stays on the Mac: the problem for the iPad has only the last line.
        #expect(failed.problem?.detail == lines[1])
        #expect(failed.problem?.parts == nil)

        // A failure for another reason, here an unknown space, leaves the note alone.
        _ = await store.toggle("nope", force: false)
        #expect(store.hookFailures.count == 1)

        // A second failing hook in another space: both are kept.
        await rig.hooks.setFailure(HookError(command: "make down", reason: "exit code 2"))
        _ = await store.toggle("phpMyFAQ", force: false)
        #expect(store.hookFailures.map(\.space) == ["Voltopia", "phpMyFAQ"])
        #expect(store.hookFailures[1].output.isEmpty)
        store.dismissHookFailure(of: "phpMyFAQ")
        #expect(store.hookFailures.map(\.space) == ["Voltopia"])

        // The hook works again: the note goes with the successful toggle.
        await rig.hooks.setFailure(nil)
        #expect(await store.toggle("Voltopia", force: false).ok)
        #expect(store.hookFailures.isEmpty)
    }

    @Test func takesTheEndOfWhatAHookPrinted() {
        func lines(_ stdout: String, _ stderr: String) -> [String] {
            HookError.lastLines(stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
        }
        #expect(lines("building\n", "  warning: x\n\nerror: no such service\n") == ["warning: x", "error: no such service"])
        // Nothing on stderr: what it said on stdout.
        #expect(lines("step 1\nstep 2 failed\n", "") == ["step 1", "step 2 failed"])
        #expect(lines("", "") == [])
        let many = (1...25).map { "line \($0)" }.joined(separator: "\n")
        #expect(lines("", many) == (16...25).map { "line \($0)" })
        let long = lines("", String(repeating: "x", count: 500))
        #expect(long[0].count == HookError.outputLineLength)
        #expect(long[0].hasSuffix("…"))
    }

    @Test func stopsTheNamedSpacesThatAreStillIdleAndLeavesTheRestAlone() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller, arrange: { spaces in
            SpaceStatus.arranged(spaces, hidden: { $0 == "www.phpmyfaq.de" }, activeFirst: false)
        })
        await rig.hc.setTerminals(await rig.hc.terminals + [
            HcTerminal(address: "t30", agent: "claude-code", status: "idle", where: "www.phpmyfaq.de / 4"),
        ])
        await store.refresh()
        #expect(SpaceStatus.idleNames(in: store.spaces) == ["phpMyFAQ", "phpMyFAQ-4.1"])

        // Between the question and the answer, one of them got new work.
        await rig.hc.setStatus("working", of: "t2")
        let outcome = await store.stopIdle(["phpMyFAQ", "phpMyFAQ-4.1", "Voltopia", "www.phpmyfaq.de", "nope"])
        #expect(outcome == ToggleOutcome(ok: true, message: "stopped phpMyFAQ"))
        // Only the idle agent got `/exit`: not the working one, not the hidden space's,
        // and the space without an agent was not started.
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
        #expect(store.toggling.isEmpty)
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.state == .off)
        #expect(store.spaces.first { $0.space == "phpMyFAQ-4.1" }?.state == .busy)
    }

    @Test func saysWhichSpacesCouldNotBeStopped() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller)
        await store.refresh()
        await rig.hc.setSendError(.failed(command: "send", exitCode: 9, kind: "blocked", message: "t2 is blocked"), for: "t2")
        let outcome = await store.stopIdle(["phpMyFAQ", "phpMyFAQ-4.1"])
        #expect(outcome.ok == false)
        #expect(outcome.problem?.code == "stop_idle_partial")
        #expect(outcome.problem?.parts?.map(\.space) == ["phpMyFAQ-4.1"])
        #expect(outcome.text(.de) == "Nicht alle Spaces wurden beendet. phpMyFAQ-4.1: Nicht vollständig beendet. t2: Der Agent ist blockiert und nimmt keine Eingabe an.")
        // The other one was stopped all the same.
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.state == .off)
        #expect(await store.stopIdle([]) == ToggleOutcome(ok: true, message: "no idle space to stop"))
    }

    @Test func keepsTheLastListWhenHcFails() async throws {
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller)
        await store.refresh()
        await rig.hc.setListError(.timedOut(command: "ls", seconds: 20))
        await store.refresh()
        #expect(store.spaces.count == 4)
        #expect(store.listError == "hc ls did not answer within 20 s")
        #expect(store.listProblem?.text(.de) == "hc hat nicht rechtzeitig geantwortet (hc ls).")
        await rig.hc.setListError(nil)
        await store.refresh()
        #expect(store.listError == nil)
        #expect(store.listProblem == nil)
    }
}

/// A clock the test sets by hand, in seconds since 1970.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval

    init(_ seconds: TimeInterval) { self.seconds = seconds }

    func set(_ seconds: TimeInterval) { lock.withLock { self.seconds = seconds } }
    var date: Date { lock.withLock { Date(timeIntervalSince1970: seconds) } }
}
