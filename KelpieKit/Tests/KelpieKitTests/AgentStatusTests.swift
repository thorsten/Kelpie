import Foundation
import Testing
@testable import KelpieKit

@Suite struct AgentStatusTests {
    func agent(_ status: String?, msg: String? = nil, kind: String? = nil, progress: Int? = nil, tab: Int? = nil) -> AgentStatus {
        AgentStatus(address: "t1", agent: "claude-code", status: status, msg: msg, kind: kind, progress: progress, tab: tab)
    }

    @Test func anAgentHasAStateOfItsOwn() {
        #expect(agent("idle").state == .idle)
        #expect(agent("done").state == .idle)
        #expect(agent("working").state == .busy)
        #expect(agent("blocked").state == .blocked)
        #expect(agent("error").state == .blocked)
        // An unknown word, or none: it runs, so it works.
        #expect(agent("thinking").state == .busy)
        #expect(agent(nil).state == .busy)
    }

    @Test func itsWordsAreThoseOfASpace() {
        #expect(agent("working").stateLabel(.de) == "arbeitet")
        #expect(agent("error").stateLabel(.en) == "Error")
        #expect(agent("working", msg: "  Running tests \n").hint(.de) == "Running tests")
        #expect(agent("working").hint(.de) == nil)
        #expect(agent("blocked", kind: "permission").hint(.de) == "wartet auf eine Erlaubnis")
        #expect(agent("blocked", kind: "question").hint(.en) == "waiting for an answer")
        #expect(agent("blocked").hint(.en) == "waiting for you")
        #expect(agent("error").hint(.en) == "reports an error")
        // Its own text wins over the reason.
        #expect(agent("blocked", msg: "May I delete the cache?", kind: "permission").hint(.en) == "May I delete the cache?")
        #expect(agent("working", progress: 140).shownProgress == 100)
        #expect(agent("working").shownProgress == nil)
        #expect(agent("idle", tab: 2).place(.de) == "Tab 2")
        #expect(agent("idle").place(.en) == nil)
        #expect(Wording.agentCount(3) == "3 Agents")
    }

    @Test func theTabIsSentAndAnOlderMacsStatusStillReads() throws {
        let status = Space(name: "A", tabs: [
            SpaceTab(number: 3, terminal: HcTerminal(address: "t9", agent: "codex", status: "working")),
            SpaceTab(number: 1, terminal: HcTerminal(address: "t4", agent: "claude-code", status: "blocked")),
            SpaceTab(number: 2, terminal: HcTerminal(address: "t5", agent: HcTerminal.shellAgent, status: nil)),
        ]).status
        // By tab number, shells left out.
        #expect(status.agents.map(\.tab) == [1, 3])
        #expect(status.agents.map(\.address) == ["t4", "t9"])
        let line = DeckCodec.encode(.status(spaces: [status]))
        #expect(String(decoding: line, as: UTF8.self).contains(#""tab":3"#))
        #expect(try DeckCodec.decode(line.dropLast()) == .status(spaces: [status]))

        let old = #"{"type":"status","spaces":[{"space":"A","state":"busy","terminals":1,"agents":[{"address":"t1","agent":"claude-code","status":"working"}]}]}"#
        guard case let .status(spaces, _)? = try DeckCodec.decode(Data(old.utf8)) else {
            Issue.record("no status")
            return
        }
        #expect(spaces[0].agents[0].tab == nil)
    }
}
