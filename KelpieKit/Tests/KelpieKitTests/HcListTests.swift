import Foundation
import Testing
@testable import KelpieKit

@Suite struct HcListTests {
    let spaces: [Space]

    init() throws {
        spaces = Space.spaces(from: try HcListParser.terminals(from: Fixtures.hcList))
    }

    func space(_ name: String) throws -> Space {
        try #require(spaces.first { $0.name == name })
    }

    @Test func fixtureHasSixSpacesSortedCaseInsensitively() {
        #expect(spaces.map(\.name) == [
            "handball-trikot-bestellung.de", "maintenance-agent", "phpMyFAQ", "phpMyFAQ-4.1",
            "Sandbox Watcher", "www.phpmyfaq.de",
        ])
    }

    @Test func tabNumbersAreParsedAndOrdered() throws {
        let phpMyFAQ = try space("phpMyFAQ")
        #expect(phpMyFAQ.tabs.map(\.number) == [1, 2, 3])
        #expect(phpMyFAQ.tabs.map(\.terminal.address) == ["t1", "t1h", "t12"])
    }

    @Test func statesFromTheFixture() throws {
        #expect(try space("phpMyFAQ").state == .idle)
        #expect(try space("phpMyFAQ-4.1").state == .idle)
        #expect(try space("maintenance-agent").state == .off)
        #expect(try space("Sandbox Watcher").state == .off)
    }

    @Test func groupsByWhereNotByCwd() throws {
        // t1f sits in the phpMyFAQ folder but belongs to the space maintenance-agent.
        #expect(try space("maintenance-agent").tabs.map(\.terminal.address) == ["t1f"])
        #expect(try space("handball-trikot-bestellung.de").cwd == "/Users/thorsten/htdocs/sandbox-watcher")
    }

    @Test func splitWhere() {
        #expect(HcListParser.splitWhere("Sandbox Watcher / 1")?.space == "Sandbox Watcher")
        #expect(HcListParser.splitWhere("www.phpmyfaq.de / 12")?.tab == 12)
        // Greedy like ^(.*) / (\d+)$: the last separator counts.
        #expect(HcListParser.splitWhere("a / 2 / 3")?.space == "a / 2")
        #expect(HcListParser.splitWhere("phpMyFAQ") == nil)
        #expect(HcListParser.splitWhere("phpMyFAQ / ") == nil)
        #expect(HcListParser.splitWhere("phpMyFAQ / x1") == nil)
        #expect(HcListParser.splitWhere("phpMyFAQ /1") == nil)
    }

    @Test func terminalsOutsideASpaceAndFinishedOnesAreLeftOut() throws {
        let json = Data(#"""
        {"terminals":[
         {"address":"t1","agent":"zsh","where":"A / 1"},
         {"address":"t2","agent":"zsh"},
         {"address":"t3","agent":"zsh","state":"finished","where":"A / 2"},
         {"address":"t4","agent":"zsh","where":"no tab"}
        ]}
        """#.utf8)
        let spaces = Space.spaces(from: try HcListParser.terminals(from: json))
        #expect(spaces.map(\.name) == ["A"])
        #expect(spaces[0].tabs.map(\.terminal.address) == ["t1"])
    }

    @Test func invalidOutputThrows() {
        #expect(throws: HcListError.self) { try HcListParser.terminals(from: Data("not json".utf8)) }
        #expect(throws: HcListError.self) { try HcListParser.terminals(from: Data(#"{"spaces":[]}"#.utf8)) }
    }

    @Test func statusMessageShape() throws {
        let status = try space("phpMyFAQ").status
        #expect(status == SpaceStatus(
            space: "phpMyFAQ", state: .idle, terminals: 3,
            agents: [AgentStatus(address: "t1", agent: "claude-code", status: "idle", tab: 1)]
        ))
    }
}

@Suite struct SpaceStateTests {
    func agent(_ status: String?) -> HcTerminal {
        HcTerminal(address: "t1", agent: "claude-code", status: status)
    }

    @Test func sinceComesFromTheAgentsThatMakeTheState() {
        func agent(_ status: String, _ since: Int?) -> SpaceTab {
            var terminal = HcTerminal(address: "t\(since ?? 0)", agent: "claude-code", status: status)
            terminal.statusSince = since
            return SpaceTab(number: 1, terminal: terminal)
        }
        func since(_ tabs: [SpaceTab]) -> Int? { Space(name: "A", tabs: tabs).since }
        // Blocked since the first agent that needs a person; the others do not count.
        #expect(since([agent("working", 100), agent("blocked", 300), agent("error", 200)]) == 200)
        // Busy since the first agent that is not idle.
        #expect(since([agent("idle", 50), agent("working", 300), agent("working", 200)]) == 200)
        // Idle since the last agent came to rest.
        #expect(since([agent("idle", 100), agent("done", 300)]) == 300)
        // One of them without a time: unknown.
        #expect(since([agent("idle", 100), agent("done", nil)]) == nil)
        #expect(since([agent("working", nil), agent("idle", 100)]) == nil)
        #expect(since([SpaceTab(number: 1, terminal: HcTerminal(address: "t9", agent: "zsh"))]) == nil)
    }

    @Test func noAgentIsOff() {
        #expect(Space.state(ofAgents: []) == .off)
    }

    @Test func allIdleIsIdle() {
        #expect(Space.state(ofAgents: [agent("idle"), agent("idle")]) == .idle)
    }

    @Test func aBlockedAgentMakesTheSpaceBlockedEvenNextToAWorkingOne() {
        #expect(Space.state(ofAgents: [agent("blocked")]) == .blocked)
        #expect(Space.state(ofAgents: [agent("working"), agent("blocked"), agent("idle")]) == .blocked)
        #expect(SpaceState.blocked.needsForce)
        #expect(SpaceState.busy.needsForce)
        #expect(SpaceState.idle.needsForce == false)
        #expect(SpaceState.off.needsForce == false)
    }

    @Test func anErrorNeedsAPersonToo() {
        #expect(Space.state(ofAgents: [agent("error")]) == .blocked)
        #expect(Space.state(ofAgents: [agent("working"), agent("error")]) == .blocked)
    }

    /// Claude Code reports `done` after a finished turn; the agent waits at its prompt.
    @Test func doneCountsAsIdle() {
        #expect(Space.state(ofAgents: [agent("done")]) == .idle)
        #expect(Space.state(ofAgents: [agent("idle"), agent("done")]) == .idle)
        #expect(Space.state(ofAgents: [agent("done"), agent("working")]) == .busy)
    }

    @Test(arguments: ["working", "something-new", ""])
    func anyOtherStatusIsBusy(status: String) {
        #expect(Space.state(ofAgents: [agent("idle"), agent(status)]) == .busy)
    }

    @Test func missingStatusIsBusy() {
        #expect(Space.state(ofAgents: [agent(nil)]) == .busy)
    }

    @Test func shellsDoNotCount() {
        let space = Space(name: "A", tabs: [
            SpaceTab(number: 2, terminal: HcTerminal(address: "t2", agent: "zsh")),
            SpaceTab(number: 1, terminal: HcTerminal(address: "t1", agent: "zsh")),
        ])
        #expect(space.state == .off)
        #expect(space.firstFreeShell?.address == "t1")
    }
}
