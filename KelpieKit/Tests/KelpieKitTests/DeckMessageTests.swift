import Foundation
import Testing
@testable import KelpieKit

@Suite struct DeckCodecTests {
    static let samples: [DeckMessage] = [
        .hello(version: DeckProtocol.version, host: "Mac mini"),
        .status(spaces: [SpaceStatus(
            space: "phpMyFAQ", state: .idle, terminals: 3,
            agents: [AgentStatus(address: "t1", agent: "claude-code", status: "idle")]
        )]),
        .result(id: "A-1", ok: true, message: "started 'sandbox run claude' in t9"),
        .toggle(id: "A-2", space: "Sandbox Watcher", force: true),
    ]

    @Test(arguments: samples) func roundTrip(message: DeckMessage) throws {
        let line = DeckCodec.encode(message)
        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false)
        #expect(try DeckCodec.decode(line.dropLast()) == message)
    }

    @Test func decodesTheExamplesFromTheSpec() throws {
        let status = #"{"type":"status","spaces":[{"space":"phpMyFAQ","state":"idle","terminals":3,"agents":[{"address":"t1","agent":"claude-code","status":"idle"}]}]}"#
        #expect(try DeckCodec.decode(Data(status.utf8)) == Self.samples[1])
        let toggle = #"{"type":"toggle","id":"x","space":"phpMyFAQ","force":false}"#
        #expect(try DeckCodec.decode(Data(toggle.utf8)) == .toggle(id: "x", space: "phpMyFAQ", force: false))
    }

    @Test func carriesTheBlockedStateAndTheAgentsText() throws {
        let line = #"{"type":"status","spaces":[{"space":"A","state":"blocked","terminals":2,"agents":[{"address":"t1","agent":"claude-code","status":"working","msg":"Running tests","progress":40},{"address":"t2","agent":"claude-code","status":"blocked","msg":"May I run rm?","kind":"permission"}]}]}"#
        guard case let .status(spaces)? = try DeckCodec.decode(Data(line.utf8)) else {
            Issue.record("expected a status")
            return
        }
        #expect(spaces[0].state == .blocked)
        #expect(spaces[0].agents[0].progress == 40)
        // The blocked agent leads, not the first one.
        #expect(spaces[0].leadingAgent?.address == "t2")
        #expect(spaces[0].detail == "May I run rm?")
        #expect(spaces[0].leadingAgent?.kind == "permission")
        #expect(try DeckCodec.decode(DeckCodec.encode(.status(spaces: spaces)).dropLast()) == .status(spaces: spaces))
    }

    @Test func detailComesFromTheFirstAgentThatIsNotIdle() {
        func agent(_ status: String, _ msg: String?) -> AgentStatus {
            AgentStatus(address: "t", agent: "claude-code", status: status, msg: msg)
        }
        func space(_ agents: [AgentStatus]) -> SpaceStatus {
            SpaceStatus(space: "A", state: .busy, terminals: agents.count, agents: agents)
        }
        #expect(space([agent("idle", "old"), agent("working", "Reading files")]).detail == "Reading files")
        #expect(space([agent("idle", "leftover")]).detail == nil)
        #expect(space([agent("working", nil)]).detail == nil)
        #expect(space([agent("working", "   ")]).detail == nil)
        #expect(space([]).detail == nil)
    }

    @Test func wordingForBlockedAndError() {
        func space(_ state: SpaceState, _ status: String, msg: String? = nil, kind: String? = nil) -> SpaceStatus {
            SpaceStatus(space: "A", state: state, terminals: 1, agents: [
                AgentStatus(address: "t", agent: "claude-code", status: status, msg: msg, kind: kind),
            ])
        }
        #expect(space(.blocked, "blocked", kind: "permission").stateLabel == "blockiert")
        #expect(space(.blocked, "blocked", kind: "permission").hint == "wartet auf eine Erlaubnis")
        #expect(space(.blocked, "blocked", kind: "question").hint == "wartet auf eine Antwort")
        #expect(space(.blocked, "blocked", kind: "auth").hint == "wartet auf eine Anmeldung")
        #expect(space(.blocked, "blocked").hint == "wartet auf dich")
        #expect(space(.blocked, "blocked", msg: "May I?").hint == "May I?")
        #expect(space(.blocked, "error").stateLabel == "Fehler")
        #expect(space(.blocked, "error").hint == "meldet einen Fehler")
        #expect(space(.blocked, "error", msg: "API overloaded").hint == "API overloaded")
        #expect(space(.blocked, "error").stopQuestion.title == "A meldet einen Fehler.")
        #expect(space(.busy, "working").stateLabel == "arbeitet")
        #expect(space(.busy, "working").hint == nil)
        #expect(space(.busy, "working").stopQuestion.title == "A arbeitet noch.")
    }

    @Test func theVersionIsTwo() {
        #expect(DeckProtocol.version == 2)
        #expect(String(decoding: DeckCodec.encode(.hello(version: DeckProtocol.version, host: "m")), as: UTF8.self)
            == #"{"host":"m","type":"hello","v":2}"# + "\n")
    }

    @Test func unknownTypeIsIgnored() throws {
        #expect(try DeckCodec.decode(Data(#"{"type":"future","x":1}"#.utf8)) == nil)
    }

    @Test func unknownFieldsAreIgnoredAndForceDefaultsToFalse() throws {
        let line = #"{"type":"toggle","id":"x","space":"A","later":{"a":[1]}}"#
        #expect(try DeckCodec.decode(Data(line.utf8)) == .toggle(id: "x", space: "A", force: false))
    }

    @Test(arguments: [
        "not json", "[]", "42", #"{"no":"type"}"#, #"{"type":7}"#,
        #"{"type":"toggle","id":"x"}"#, #"{"type":"status","spaces":[{"space":"A","state":"purple","terminals":1,"agents":[]}]}"#,
    ])
    func invalidLinesThrow(line: String) {
        #expect(throws: DeckCodecError.self) { try DeckCodec.decode(Data(line.utf8)) }
    }
}

@Suite struct LineFramerTests {
    let hello = DeckMessage.hello(version: DeckProtocol.version, host: "Mac mini")
    let toggle = DeckMessage.toggle(id: "1", space: "A", force: false)

    @Test func splitLineIsJoined() throws {
        var framer = LineFramer()
        let line = DeckCodec.encode(hello)
        var messages: [DeckMessage] = []
        for byte in line { messages += try framer.messages(from: Data([byte])) }
        #expect(messages == [hello])
    }

    @Test func concatenatedLinesAreSeparated() throws {
        var framer = LineFramer()
        let data = DeckCodec.encode(hello) + DeckCodec.encode(toggle) + DeckCodec.encode(hello).prefix(5)
        #expect(try framer.messages(from: data) == [hello, toggle])
        #expect(try framer.messages(from: DeckCodec.encode(hello).dropFirst(5)) == [hello])
    }

    @Test func emptyLinesAreSkipped() throws {
        var framer = LineFramer()
        #expect(try framer.messages(from: Data("\n\n".utf8) + DeckCodec.encode(toggle)) == [toggle])
    }

    @Test func lineAtTheLimitPassesAndOneByteMoreThrows() throws {
        var framer = LineFramer(maxLineBytes: 8)
        #expect(try framer.append(Data("12345678\n".utf8)) == [Data("12345678".utf8)])
        #expect(throws: DeckCodecError.oversized) { try framer.append(Data("123456789\n".utf8)) }
    }

    @Test func oversizedMessageWithoutNewlineThrows() {
        var framer = LineFramer()
        #expect(throws: DeckCodecError.oversized) {
            try framer.append(Data(repeating: 0x61, count: DeckProtocol.maxLineBytes + 1))
        }
    }

    @Test func invalidJSONThrows() {
        var framer = LineFramer()
        #expect(throws: DeckCodecError.self) { try framer.messages(from: Data("{oops\n".utf8)) }
    }
}
