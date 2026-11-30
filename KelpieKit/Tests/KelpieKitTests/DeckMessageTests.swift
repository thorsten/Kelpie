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

    @Test func aStartWithANamedAgentTravelsAsItsName() throws {
        let start = DeckMessage.start(id: "7", space: "Voltopia", name: "Codex")
        let line = DeckCodec.encode(start)
        #expect(String(decoding: line, as: UTF8.self) == #"{"id":"7","name":"Codex","space":"Voltopia","type":"start"}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == start)
        // A status from a Mac before 0.9.0 has no starters.
        let old = #"{"type":"status","spaces":[{"space":"A","state":"off","terminals":1,"agents":[]}]}"#
        guard case let .status(spaces, _)? = try DeckCodec.decode(Data(old.utf8)) else {
            Issue.record("no status")
            return
        }
        #expect(spaces[0].starters == nil)
    }

    @Test func theDeviceSaysWhetherItIsAPhone() throws {
        let hello = DeckMessage.hello(version: 2, host: "iPhone", device: DeckProtocol.devicePhone)
        let line = DeckCodec.encode(hello)
        #expect(String(decoding: line, as: UTF8.self).contains(#""device":"phone""#))
        #expect(try DeckCodec.decode(line.dropLast()) == hello)
        // An app before 0.7.0 says nothing, and then it is an iPad.
        let old = #"{"type":"hello","v":2,"host":"iPad mini"}"#
        #expect(try DeckCodec.decode(Data(old.utf8)) == .hello(version: 2, host: "iPad mini"))
        #expect(Wording.device(nil) == "iPad")
        #expect(Wording.device(DeckProtocol.devicePad) == "iPad")
        #expect(Wording.device(DeckProtocol.devicePhone) == "iPhone")
        #expect(Wording.device("watch") == "iPad")
    }

    @Test func carriesTheBlockedStateAndTheAgentsText() throws {
        let line = #"{"type":"status","spaces":[{"space":"A","state":"blocked","terminals":2,"agents":[{"address":"t1","agent":"claude-code","status":"working","msg":"Running tests","progress":40},{"address":"t2","agent":"claude-code","status":"blocked","msg":"May I run rm?","kind":"permission"}]}]}"#
        guard case let .status(spaces, _)? = try DeckCodec.decode(Data(line.utf8)) else {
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

    @Test func theMacSaysWhatItCanAndTheIPadMayAskForAnInterrupt() throws {
        let hello = DeckMessage.hello(version: 2, host: "Mac mini", language: .de, can: ["interrupt"])
        let line = DeckCodec.encode(hello)
        #expect(String(decoding: line, as: UTF8.self) == #"{"can":["interrupt"],"host":"Mac mini","lang":"de","type":"hello","v":2}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == hello)
        // An app before 0.4.5 says nothing, and nothing is assumed.
        #expect(try DeckCodec.decode(Data(#"{"type":"hello","v":2,"host":"m"}"#.utf8)) == .hello(version: 2, host: "m", can: []))

        let stop = DeckMessage.stopIdle(id: "y", spaces: ["api", "docs.example.org"])
        #expect(String(decoding: DeckCodec.encode(stop), as: UTF8.self) == #"{"id":"y","spaces":["api","docs.example.org"],"type":"stop_idle"}"# + "\n")
        #expect(try DeckCodec.decode(DeckCodec.encode(stop).dropLast()) == stop)
        #expect(Wording.stopIdleQuestion(["api"], .de).title == "1 bereiten Space beenden?")
        #expect(Wording.stopIdleQuestion(["api", "blog"], .en).title == "Stop 2 ready spaces?")
        #expect(Wording.stopIdleQuestion(["api", "blog"], .en).text.hasPrefix("api, blog\n\n"))

        let restart = DeckMessage.restart(id: "z", space: "api", force: true)
        #expect(String(decoding: DeckCodec.encode(restart), as: UTF8.self) == #"{"force":true,"id":"z","space":"api","type":"restart"}"# + "\n")
        #expect(try DeckCodec.decode(DeckCodec.encode(restart).dropLast()) == restart)
        #expect(try DeckCodec.decode(Data(#"{"type":"restart","id":"z","space":"api"}"#.utf8)) == .restart(id: "z", space: "api", force: false))

        let interrupt = DeckMessage.interrupt(id: "x", space: "phpMyFAQ")
        #expect(String(decoding: DeckCodec.encode(interrupt), as: UTF8.self) == #"{"id":"x","space":"phpMyFAQ","type":"interrupt"}"# + "\n")
        #expect(try DeckCodec.decode(DeckCodec.encode(interrupt).dropLast()) == interrupt)
    }

    @Test func aResultMaySayWhatKindOfProblemItIs() throws {
        let part = SpaceProblem(.hcBlocked, message: "hc send failed (blocked): t1 is blocked", terminal: "t1", detail: "t1 is blocked")
        let problem = SpaceProblem(.partial, message: "'A' was not stopped completely", parts: [part])
        let message = DeckMessage.result(id: "x", ok: false, message: problem.message, problem: problem)
        let line = DeckCodec.encode(message)
        #expect(String(decoding: line, as: UTF8.self) == #"{"id":"x","message":"'A' was not stopped completely","ok":false,"problem":{"code":"partial","message":"'A' was not stopped completely","parts":[{"code":"hc_blocked","detail":"t1 is blocked","message":"hc send failed (blocked): t1 is blocked","terminal":"t1"}]},"type":"result"}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == message)
        // Without it (a success, or a Mac app before 0.4.2) nothing is missing.
        let plain = #"{"type":"result","id":"x","ok":false,"message":"boom"}"#
        #expect(try DeckCodec.decode(Data(plain.utf8)) == .result(id: "x", ok: false, message: "boom"))
    }

    @Test func everyKindOfProblemHasWordsInBothLanguages() {
        for code in SpaceProblem.Code.allCases {
            let problem = SpaceProblem(code, message: "english fallback", command: "make up", action: "Tests", detail: "detail")
            for language in [Language.de, .en] {
                let text = problem.text(language)
                #expect(!text.isEmpty && text != "english fallback", "\(code) in \(language)")
            }
            #expect(problem.text(.de) != problem.text(.en), "\(code)")
        }
        var unknown = SpaceProblem(.busy, message: "english fallback")
        unknown.code = "from_the_future"
        #expect(unknown.text(.de) == "english fallback")
    }

    @Test func carriesSinceAndTheMacsTime() throws {
        let spaces = [
            SpaceStatus(space: "A", state: .blocked, terminals: 1, agents: [], since: 1_795_000_000),
            SpaceStatus(space: "B", state: .idle, terminals: 1, agents: []),
        ]
        let line = DeckCodec.encode(.status(spaces: spaces, now: 1_795_000_240))
        #expect(String(decoding: line, as: UTF8.self) == #"{"now":1795000240,"spaces":[{"agents":[],"since":1795000000,"space":"A","state":"blocked","terminals":1},{"agents":[],"space":"B","state":"idle","terminals":1}],"type":"status"}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == .status(spaces: spaces, now: 1_795_000_240))
        // A Mac that does not know the fields yet sends neither.
        let old = #"{"type":"status","spaces":[{"space":"B","state":"idle","terminals":1,"agents":[]}]}"#
        #expect(try DeckCodec.decode(Data(old.utf8)) == .status(spaces: [spaces[1]], now: nil))
    }

    @Test func saysForHowLongInAtMostTwoUnits() {
        #expect(Wording.duration(seconds: 59, .en) == nil)
        #expect(Wording.duration(seconds: 60, .en) == "1 min")
        #expect(Wording.duration(seconds: 59 * 60 + 59, .de) == "59 min")
        #expect(Wording.duration(seconds: 3600, .de) == "1 h")
        #expect(Wording.duration(seconds: 3900, .en) == "1 h 5 min")
        #expect(Wording.duration(seconds: 86400, .en) == "1 d")
        #expect(Wording.duration(seconds: 2 * 86400 + 3 * 3600 + 120, .en) == "2 d 3 h")
        #expect(Wording.duration(seconds: 2 * 86400 + 3 * 3600, .de) == "2 T 3 h")

        func space(_ state: SpaceState) -> SpaceStatus {
            SpaceStatus(space: "A", state: state, terminals: 1, agents: [])
        }
        #expect(space(.blocked).stateLabel(.de, secondsInState: 240) == "blockiert · 4 min")
        #expect(space(.busy).stateLabel(.en, secondsInState: 3900) == "working · 1 h 5 min")
        #expect(space(.idle).stateLabel(.en, secondsInState: 30) == "ready")
        #expect(space(.idle).stateLabel(.en, secondsInState: nil) == "ready")
        #expect(space(.off).stateLabel(.en, secondsInState: 7200) == "off")
    }

    @Test func progressComesFromTheLeadingAgentAndStaysWithinBounds() {
        func space(_ agents: [AgentStatus]) -> SpaceStatus {
            SpaceStatus(space: "A", state: .busy, terminals: agents.count, agents: agents)
        }
        func agent(_ status: String, _ progress: Int?) -> AgentStatus {
            AgentStatus(address: "t", agent: "claude-code", status: status, progress: progress)
        }
        #expect(space([agent("idle", 10), agent("working", 40)]).progress == 40)
        #expect(space([agent("working", nil), agent("working", 40)]).progress == nil)
        #expect(space([agent("working", 140)]).progress == 100)
        #expect(space([agent("working", -5)]).progress == 0)
        // An idle agent's leftover number is not shown.
        #expect(space([agent("done", 100)]).progress == nil)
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
        #expect(space([agent("done", "leftover"), agent("working", "Reading files")]).detail == "Reading files")
        #expect(space([agent("done", "leftover")]).detail == nil)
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
        #expect(space(.blocked, "blocked", kind: "permission").stateLabel(.de) == "blockiert")
        #expect(space(.blocked, "blocked", kind: "permission").hint(.de) == "wartet auf eine Erlaubnis")
        #expect(space(.blocked, "blocked", kind: "question").hint(.de) == "wartet auf eine Antwort")
        #expect(space(.blocked, "blocked", kind: "auth").hint(.de) == "wartet auf eine Anmeldung")
        #expect(space(.blocked, "blocked").hint(.de) == "wartet auf dich")
        #expect(space(.blocked, "blocked", msg: "May I?").hint(.de) == "May I?")
        #expect(space(.blocked, "error").stateLabel(.de) == "Fehler")
        #expect(space(.blocked, "error").hint(.de) == "meldet einen Fehler")
        #expect(space(.blocked, "error", msg: "API overloaded").hint(.de) == "API overloaded")
        #expect(space(.blocked, "error").stopQuestion(.de).title == "A meldet einen Fehler.")
        #expect(space(.busy, "working").stateLabel(.de) == "arbeitet")
        #expect(space(.busy, "working").hint(.de) == nil)
        #expect(space(.busy, "working").stopQuestion(.de).title == "A arbeitet noch.")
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

@Suite struct SpaceEventTests {
    func space(_ name: String, _ state: SpaceState, status: String? = nil, msg: String? = nil, kind: String? = nil) -> SpaceStatus {
        SpaceStatus(space: name, state: state, terminals: 1, agents: status.map {
            [AgentStatus(address: "t", agent: "claude-code", status: $0, msg: msg, kind: kind)]
        } ?? [])
    }

    func kinds(_ old: SpaceState, _ new: SpaceState) -> [SpaceEvent.Kind] {
        SpaceEvent.events(from: [space("A", old)], to: [space("A", new)]).map(\.kind)
    }

    @Test func becomingBlockedNeedsYouFromAnyState() {
        #expect(kinds(.busy, .blocked) == [.needsYou])
        #expect(kinds(.idle, .blocked) == [.needsYou])
        #expect(kinds(.off, .blocked) == [.needsYou])
    }

    @Test func onlyBusyToIdleIsFinished() {
        #expect(kinds(.busy, .idle) == [.finished])
        #expect(kinds(.blocked, .idle).isEmpty)
        #expect(kinds(.off, .idle).isEmpty)
        #expect(kinds(.busy, .off).isEmpty)
        #expect(kinds(.idle, .busy).isEmpty)
        #expect(kinds(.blocked, .busy).isEmpty)
    }

    @Test func noChangeAndNewSpacesReportNothing() {
        #expect(kinds(.blocked, .blocked).isEmpty)
        #expect(kinds(.idle, .idle).isEmpty)
        #expect(SpaceEvent.events(from: [], to: [space("A", .blocked)]).isEmpty)
        #expect(SpaceEvent.events(from: [space("B", .busy)], to: [space("A", .blocked)]).isEmpty)
    }

    @Test func reportsEverySpaceThatChanged() {
        let events = SpaceEvent.events(
            from: [space("A", .busy), space("B", .busy), space("C", .idle)],
            to: [space("A", .idle), space("B", .blocked), space("C", .idle)]
        )
        #expect(events.map(\.space.space) == ["A", "B"])
        #expect(events.map(\.kind) == [.finished, .needsYou])
    }

    @Test func noticeWording() {
        func notice(_ kind: SpaceEvent.Kind, _ space: SpaceStatus) -> [String] {
            let notice = SpaceEvent(kind: kind, space: space).notice(.de)
            return [notice.title, notice.text]
        }
        #expect(notice(.needsYou, space("A", .blocked, status: "blocked", msg: "May I run rm?"))
            == ["A wartet auf dich", "May I run rm?"])
        #expect(notice(.needsYou, space("A", .blocked, status: "blocked", kind: "permission"))
            == ["A wartet auf dich", "wartet auf eine Erlaubnis"])
        #expect(notice(.needsYou, space("A", .blocked, status: "error"))
            == ["A meldet einen Fehler", ""])
        #expect(notice(.needsYou, space("A", .blocked, status: "error", msg: "API overloaded"))
            == ["A meldet einen Fehler", "API overloaded"])
        #expect(notice(.finished, space("A", .idle, status: "idle"))
            == ["A ist fertig", "Der Agent ist bereit für die nächste Aufgabe."])
    }
}

@Suite struct LanguageTests {
    func space(_ state: SpaceState, _ status: String, msg: String? = nil, kind: String? = nil) -> SpaceStatus {
        SpaceStatus(space: "A", state: state, terminals: 1, agents: [
            AgentStatus(address: "t", agent: "claude-code", status: status, msg: msg, kind: kind),
        ])
    }

    @Test func settingPicksTheLanguageAndAnythingElseFollowsTheSystem() {
        #expect(Language(setting: "de") == .de)
        #expect(Language(setting: "en") == .en)
        #expect(Language(setting: "system") == Language.system)
        #expect(Language(setting: nil) == Language.system)
        #expect(Language(setting: "fr") == Language.system)
    }

    @Test func systemLanguageIsGermanOnlyForGerman() {
        #expect(Language.language(forPreferred: ["de-DE", "en-US"]) == .de)
        #expect(Language.language(forPreferred: ["de"]) == .de)
        #expect(Language.language(forPreferred: ["en-GB", "de-DE"]) == .en)
        #expect(Language.language(forPreferred: ["fr-FR"]) == .en)
        #expect(Language.language(forPreferred: []) == .en)
    }

    @Test func englishWording() {
        #expect(SpaceState.allCasesForTest.map { $0.label(.en) } == ["off", "ready", "working", "blocked"])
        #expect(SpaceState.allCasesForTest.map { $0.label(.de) } == ["aus", "bereit", "arbeitet", "blockiert"])
        #expect(space(.blocked, "error").stateLabel(.en) == "Error")
        #expect(space(.blocked, "error").hint(.en) == "reports an error")
        #expect(space(.blocked, "blocked", kind: "permission").hint(.en) == "waiting for permission")
        #expect(space(.blocked, "blocked", kind: "question").hint(.en) == "waiting for an answer")
        #expect(space(.blocked, "blocked", kind: "auth").hint(.en) == "waiting for sign-in")
        #expect(space(.blocked, "blocked").hint(.en) == "waiting for you")
        // The agent's own text is never translated.
        #expect(space(.busy, "working", msg: "Tests laufen").hint(.en) == "Tests laufen")
        #expect(space(.busy, "working").stopQuestion(.en).title == "A is still working.")
        #expect(space(.blocked, "blocked").stopQuestion(.en).title == "A is waiting for you.")
        #expect(Wording.activeCount(3, of: 14, .en) == "3 of 14 active")
        #expect(Wording.activeCount(3, of: 14, .de) == "3 von 14 aktiv")
    }

    @Test func englishNotices() {
        let finished = SpaceEvent(kind: .finished, space: space(.idle, "idle")).notice(.en)
        #expect(finished.title == "A is finished")
        #expect(finished.text == "The agent is ready for the next task.")
        let needsYou = SpaceEvent(kind: .needsYou, space: space(.blocked, "blocked", kind: "permission")).notice(.en)
        #expect(needsYou.title == "A is waiting for you")
        #expect(needsYou.text == "waiting for permission")
    }

    @Test func helloCarriesTheLanguageAndOldPeersIgnoreIt() throws {
        let line = DeckCodec.encode(.hello(version: 2, host: "Mac mini", language: .en))
        #expect(String(decoding: line, as: UTF8.self) == #"{"host":"Mac mini","lang":"en","type":"hello","v":2}"# + "\n")
        #expect(try DeckCodec.decode(line.dropLast()) == .hello(version: 2, host: "Mac mini", language: .en))
        // Without the field, and with a language this build does not know.
        #expect(try DeckCodec.decode(Data(#"{"type":"hello","v":2,"host":"m"}"#.utf8)) == .hello(version: 2, host: "m"))
        #expect(try DeckCodec.decode(Data(#"{"type":"hello","v":2,"host":"m","lang":"fr"}"#.utf8)) == .hello(version: 2, host: "m"))
    }
}

extension SpaceState {
    static let allCasesForTest: [SpaceState] = [.off, .idle, .busy, .blocked]
}
