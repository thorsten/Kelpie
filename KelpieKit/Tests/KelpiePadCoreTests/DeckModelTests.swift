import Foundation
import KelpieKit
import Testing
@testable import KelpiePadCore

/// The Mac's end of a connection, in memory.
final class FakeMac: DeckConnection, @unchecked Sendable {
    let incoming: AsyncThrowingStream<Data, any Error>
    private let toPad: AsyncThrowingStream<Data, any Error>.Continuation
    private let lock = NSLock()
    private var received = Data()
    private(set) var isClosed = false

    init() {
        (incoming, toPad) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
    }

    func send(_ data: Data) async throws {
        lock.withLock { received.append(data) }
    }

    func close() {
        lock.withLock { isClosed = true }
        toPad.finish()
    }

    /// What the Mac writes to the iPad.
    func say(_ message: DeckMessage) { toPad.yield(DeckCodec.encode(message)) }
    func sayRaw(_ text: String) { toPad.yield(Data(text.utf8)) }

    /// What the iPad wrote to the Mac so far.
    var heard: [DeckMessage] {
        var framer = LineFramer()
        return (try? framer.messages(from: lock.withLock { received })) ?? []
    }

    var closed: Bool { lock.withLock { isClosed } }
}

@MainActor
func eventually(_ what: String = "", within timeout: Duration = .seconds(3), _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now + timeout
    while !condition() && ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(10))
    }
    #expect(condition(), "timed out waiting for: \(what)")
}

func space(_ name: String, _ state: SpaceState) -> SpaceStatus {
    SpaceStatus(space: name, state: state, terminals: 1, agents: [])
}

@Suite struct ProvisioningProfileTests {
    static func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// A file like `embedded.mobileprovision`: a property list inside binary wrapping.
    static func file(created: String, expires: String) -> Data {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>AppIDName</key><string>Kelpie</string>
        <key>CreationDate</key><date>\(created)</date>
        <key>ExpirationDate</key><date>\(expires)</date>
        </dict></plist>
        """
        return Data([0x30, 0x82, 0x00, 0xFF, 0x06]) + Data(plist.utf8) + Data([0x00, 0xA0, 0x82, 0x01])
    }

    @Test func readsTheDatesOutOfTheSignedFile() {
        let profile = ProvisioningProfile(data: Self.file(created: "2026-11-29T09:00:00Z", expires: "2027-11-29T09:00:00Z"))
        #expect(profile?.expires == Self.date("2027-11-29T09:00:00Z"))
        #expect(profile?.created == Self.date("2026-11-29T09:00:00Z"))
        #expect(ProvisioningProfile(data: Data("no plist in here".utf8)) == nil)
        #expect(ProvisioningProfile(data: Data("<?xml ?><plist><dict></dict></plist>".utf8)) == nil)
    }

    @Test func warnsTwoWeeksAheadForAYearLongProfile() {
        let profile = ProvisioningProfile(
            created: Self.date("2026-11-29T09:00:00Z"), expires: Self.date("2027-11-29T09:00:00Z")
        )
        #expect(profile.warningDays == 14)
        #expect(profile.warning(at: Self.date("2027-11-01T09:00:00Z"), .de) == nil)
        #expect(profile.daysLeft(at: Self.date("2027-11-14T08:00:00Z")) == 15)
        #expect(profile.warning(at: Self.date("2027-11-14T08:00:00Z"), .de) == nil)
        #expect(profile.warning(at: Self.date("2027-11-19T09:00:00Z"), .de)
            == "Diese App läuft in 10 Tagen ab (29. November 2027). Danach startet sie nicht mehr: bitte vorher vom Mac aus neu installieren.")
        #expect(profile.warning(at: Self.date("2027-11-19T09:00:00Z"), .en)
            == "This app expires in 10 days (November 29, 2027). After that it no longer starts: please install it again from the Mac before then.")
        #expect(profile.warning(at: Self.date("2027-11-28T08:00:00Z"), .en)?.hasPrefix("This app expires tomorrow (November 29, 2027). ") == true)
        #expect(profile.warning(at: Self.date("2027-11-29T08:00:00Z"), .de)?.hasPrefix("Diese App läuft heute ab. ") == true)
        #expect(profile.warning(at: Self.date("2027-11-30T09:00:00Z"), .de)?.hasPrefix("Das Profil dieser App ist seit dem 29. November 2027 abgelaufen.") == true)
    }

    @Test func aWeekLongProfileWarnsOnlyInItsLastDays() {
        let profile = ProvisioningProfile(
            created: Self.date("2026-11-29T09:00:00Z"), expires: Self.date("2026-12-06T09:00:00Z")
        )
        #expect(profile.warningDays == 2)
        #expect(profile.warning(at: Self.date("2026-11-30T09:00:00Z"), .en) == nil)
        #expect(profile.warning(at: Self.date("2026-12-04T09:00:00Z"), .en)?.hasPrefix("This app expires in 2 days") == true)
        // Without a creation date the long lead applies.
        #expect(ProvisioningProfile(created: nil, expires: profile.expires).warningDays == 14)
    }
}

@Suite @MainActor struct DeckModelTests {
    let model = DeckModel(
        deviceName: "iPad mini", statusTimeout: .milliseconds(400), toggleTimeout: .milliseconds(600),
        flashDuration: .milliseconds(300), noteDuration: .milliseconds(400), language: .de
    )
    let mac = FakeMac()

    func connect(_ spaces: [SpaceStatus] = [space("A", .off), space("B", .idle), space("C", .busy)]) async {
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        mac.say(.status(spaces: spaces))
        await eventually("connected") { model.isConnected }
    }

    @Test func showsWhatTheMacSendsAndAnswersHello() async {
        await connect()
        #expect(model.macName == "Mac mini")
        #expect(model.spaces.map(\.space) == ["A", "B", "C"])
        #expect(model.activeCount == 2)
        #expect(model.canToggle)
        await eventually("hello back") { mac.heard == [.hello(version: DeckProtocol.version, host: "iPad mini")] }
    }

    @Test func aTapSendsToggleAndWaitsUntilTheStateChanges() async throws {
        await connect()
        model.toggle(model.spaces[0])
        #expect(model.pending["A"]?.stateAtTap == .off)
        await eventually("toggle sent") { mac.heard.count == 2 }
        guard case let .toggle(id, name, force) = mac.heard[1] else {
            Issue.record("expected a toggle")
            return
        }
        #expect(name == "A")
        #expect(force == false)

        // Same state again: still waiting. A successful result alone does not end it.
        mac.say(.status(spaces: [space("A", .off), space("B", .idle), space("C", .busy)]))
        mac.say(.result(id: id, ok: true, message: "started"))
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.pending["A"] != nil)

        mac.say(.status(spaces: [space("A", .idle), space("B", .idle), space("C", .busy)]))
        await eventually("state changed") { model.pending.isEmpty }
        #expect(model.banner == nil)
    }

    @Test func aFailedResultShowsTheBanner() async {
        await connect()
        model.toggle(model.spaces[0])
        await eventually("toggle sent") { mac.heard.count == 2 }
        guard case let .toggle(id, _, _) = mac.heard[1] else { return }
        mac.say(.result(id: id, ok: false, message: "no free shell tab in 'A'"))
        await eventually("banner") { model.banner == "A: no free shell tab in 'A'" }
        #expect(model.pending.isEmpty)
    }

    @Test func aKnownProblemIsShownInTheUsersLanguage() async {
        await connect()
        model.toggle(model.spaces[0])
        await eventually("toggle sent") { mac.heard.count == 2 }
        guard case let .toggle(id, _, _) = mac.heard[1] else { return }
        let english = "no free shell tab in 'A': every shell runs a program"
        mac.say(.result(id: id, ok: false, message: english, problem: SpaceProblem(.noFreeShell, message: english)))
        await eventually("banner") { model.banner == "A: Kein freier Shell-Tab: In jedem läuft ein Programm." }

        // A kind this iPad app does not know yet: the English text as before.
        model.banner = nil
        model.toggle(model.spaces[1])
        await eventually("second toggle") { mac.heard.count == 3 }
        guard case let .toggle(next, _, _) = mac.heard[2] else { return }
        mac.sayRaw(#"{"type":"result","id":"\#(next)","ok":false,"message":"the moon is full","problem":{"code":"moon","message":"the moon is full"}}"# + "\n")
        await eventually("fallback") { model.banner == "B: the moon is full" }
    }

    @Test func forceIsPassedOn() async {
        await connect()
        model.toggle(model.spaces[2], force: true)
        await eventually("toggle sent") { mac.heard.count == 2 }
        guard case let .toggle(_, name, force) = mac.heard[1] else { return }
        #expect(name == "C")
        #expect(force)
    }

    @Test func interruptIsOnlyAskedOfAMacThatCan() async {
        // A Mac app before 0.4.5: its hello names no abilities.
        await connect()
        #expect(model.macCanInterrupt == false)
        model.interrupt(model.spaces[2])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.pending.isEmpty)
        #expect(mac.heard.count == 1)

        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini", can: [DeckProtocol.canInterrupt]))
        await eventually("can interrupt") { model.macCanInterrupt }
        model.interrupt(model.spaces[2])
        #expect(model.pending["C"]?.stateAtTap == .busy)
        await eventually("interrupt sent") { mac.heard.count == 3 }
        guard case let .interrupt(_, name) = mac.heard[2] else {
            Issue.record("expected an interrupt")
            return
        }
        #expect(name == "C")
        // The agent stopped working and stays: the "…" ends with the new state.
        mac.say(.status(spaces: [space("A", .off), space("B", .idle), space("C", .idle)]))
        await eventually("state changed") { model.pending.isEmpty }

        // A new connection starts without the ability until the Mac says so again.
        let second = FakeMac()
        model.accept(second)
        #expect(model.macCanInterrupt == false)
    }

    @Test func stopAllAsksForTheIdleSpacesAndEachWaitsForItsState() async {
        let spaces = [space("A", .idle), space("B", .idle), space("C", .busy), space("D", .off)]
        await connect(spaces)
        #expect(model.idleNames == ["A", "B"])
        // A Mac app before 0.4.6 is not asked.
        model.stopIdle(model.idleNames)
        #expect(model.pending.isEmpty)

        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini", can: [DeckProtocol.canStopIdle]))
        await eventually("can stop idle") { model.macCanStopIdle }
        // Names that are not on the board are not passed on.
        model.stopIdle(["A", "B", "nope"])
        #expect(Set(model.pending.keys) == ["A", "B"])
        await eventually("sent") { mac.heard.count == 3 }
        guard case let .stopIdle(id, names) = mac.heard[2] else {
            Issue.record("expected stop_idle")
            return
        }
        #expect(names == ["A", "B"])

        // A is off now; B could not be stopped, and the Mac says so for the whole request.
        mac.say(.status(spaces: [space("A", .off), space("B", .idle), space("C", .busy), space("D", .off)]))
        await eventually("A done") { model.pending["A"] == nil }
        #expect(model.pending["B"] != nil)
        var part = SpaceProblem(.noFreeShell, message: "x")
        part.space = "B"
        mac.say(.result(id: id, ok: false, message: "not every space was stopped: B: x",
                        problem: SpaceProblem(.stopIdlePartial, message: "not every space was stopped: B: x", parts: [part])))
        await eventually("banner") { model.banner != nil }
        #expect(model.banner == "Nicht alle Spaces wurden beendet. B: Kein freier Shell-Tab: In jedem läuft ein Programm.")
        #expect(model.pending.isEmpty)
    }

    @Test func aRestartWaitsForTheResultNotForTheFirstChange() async {
        await connect()
        // A Mac app before 0.4.8 is not asked.
        model.restart(model.spaces[1])
        #expect(model.pending.isEmpty)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini", can: [DeckProtocol.canRestart]))
        await eventually("can restart") { model.macCanRestart }

        model.restart(model.spaces[1])
        await eventually("restart sent") { mac.heard.count == 3 }
        guard case let .restart(id, name, force) = mac.heard[2] else {
            Issue.record("expected a restart")
            return
        }
        #expect(name == "B")
        #expect(force == false)

        // On its way the space is off for a moment: the "…" stays.
        mac.say(.status(spaces: [space("A", .off), space("B", .off), space("C", .busy)]))
        await eventually("off seen") { model.spaces[1].state == .off }
        #expect(model.pending["B"] != nil)
        mac.say(.status(spaces: [space("A", .off), space("B", .idle), space("C", .busy)]))
        mac.say(.result(id: id, ok: true, message: "sent '/exit' to t1; started 'sandbox run claude' in t1"))
        await eventually("done") { model.pending.isEmpty }
        #expect(model.banner == nil)

        // A failed restart says why.
        model.restart(model.spaces[2], force: true)
        await eventually("second restart sent") { mac.heard.count == 4 }
        guard case let .restart(next, _, forced) = mac.heard[3] else { return }
        #expect(forced)
        mac.say(.result(id: next, ok: false, message: "x", problem: SpaceProblem(.restartNoPrompt, message: "x")))
        await eventually("banner") { model.banner != nil }
        #expect(model.banner == "C: Der Space wurde beendet, aber kein Shell-Tab ist frei geworden. Der Agent wurde nicht neu gestartet.")
        #expect(model.pending.isEmpty)
    }

    @Test func aSpaceThatIsOffIsStartedWithAnAgentTheMacListed() async {
        var a = space("A", .off)
        a.starters = ["Codex", "Gemini"]
        var b = space("B", .idle)
        b.starters = ["Codex"]
        await connect([a, b])
        // Only a listed name, and only for a space that is off.
        model.start(model.spaces[0], with: "Plain")
        model.start(model.spaces[1], with: "Codex")
        #expect(model.pending.isEmpty)
        model.start(model.spaces[0], with: "Codex")
        #expect(model.pending["A"]?.stateAtTap == .off)
        // Not twice while it waits.
        model.start(model.spaces[0], with: "Gemini")
        await eventually("start sent") { mac.heard.count == 2 }
        guard case let .start(id, name, agent) = mac.heard[1] else {
            Issue.record("expected a start")
            return
        }
        #expect(name == "A" && agent == "Codex")
        try? await Task.sleep(for: .milliseconds(80))
        #expect(mac.heard.count == 2)

        // A refusal ends the wait and is shown.
        mac.say(.result(
            id: id, ok: false, message: "no free shell tab in 'A'",
            problem: SpaceProblem(.noFreeShell, message: "no free shell tab in 'A'")
        ))
        await eventually("refused") { model.pending["A"] == nil && model.banner != nil }

        // The next one ends like a tap: when the state changes.
        model.banner = nil
        model.start(model.spaces[0], with: "Gemini")
        await eventually("second start sent") { mac.heard.count == 3 }
        var started = space("A", .busy)
        started.starters = ["Codex", "Gemini"]
        mac.say(.status(spaces: [started, b]))
        await eventually("started") { model.pending["A"] == nil }
        #expect(model.banner == nil)
    }

    @Test func anActionIsAskedForByNameAndItsResultIsANoteOrABanner() async {
        var a = space("A", .off)
        a.actions = ["Tests", "Pull"]
        await connect([a, space("B", .idle)])
        // Only what the Mac listed for the space is ever sent.
        model.runAction("Deploy", in: model.spaces[0])
        model.runAction("Tests", in: model.spaces[1])
        model.runAction("Tests", in: model.spaces[0])
        // One at a time per space, also before the Mac says that it runs.
        model.runAction("Pull", in: model.spaces[0])
        await eventually("action sent") { mac.heard.count == 2 }
        guard case let .action(id, name, action) = mac.heard[1] else {
            Issue.record("expected an action")
            return
        }
        #expect(name == "A")
        #expect(action == "Tests")
        // The button stays usable while the action runs.
        #expect(model.pending.isEmpty)

        a.running = "Tests"
        mac.say(.status(spaces: [a, space("B", .idle)]))
        await eventually("running") { model.spaces[0].running == "Tests" }
        a.running = nil
        mac.say(.status(spaces: [a, space("B", .idle)]))
        mac.say(.result(id: id, ok: true, message: "ran 'Tests' for 'A'"))
        await eventually("note") { model.note != nil }
        #expect(model.note == "A: „Tests“ ist fertig.")
        #expect(model.banner == nil)
        // The note goes by itself.
        await eventually("note gone") { model.note == nil }

        // Meanwhile the heartbeat was due.
        mac.say(.status(spaces: [a, space("B", .idle)]))
        await eventually("still connected") { model.canToggle }
        model.runAction("Pull", in: model.spaces[0])
        await eventually("second action sent") { mac.heard.count == 3 }
        guard mac.heard.count == 3, case let .action(next, _, _) = mac.heard[2] else { return }
        mac.say(.result(id: next, ok: false, message: "x", problem: SpaceProblem(
            .actionFailed, message: "x", action: "Pull", detail: "fatal: not a git repository"
        )))
        await eventually("banner") { model.banner != nil }
        #expect(model.banner == "A: „Pull“ ist fehlgeschlagen: fatal: not a git repository")
        #expect(model.note == nil)
    }

    @Test func anActionTypedIntoATabIsNotCalledDone() async {
        var a = space("A", .off)
        a.actions = ["Dev server"]
        a.typed = ["Dev server"]
        await connect([a])
        model.runAction("Dev server", in: model.spaces[0])
        await eventually("action sent") { mac.heard.count == 2 }
        guard mac.heard.count == 2, case let .action(id, _, _) = mac.heard[1] else { return }
        mac.say(.result(id: id, ok: true, message: "typed 'Dev server' into t9b"))
        await eventually("note") { model.note != nil }
        #expect(model.note == "A: „Dev server“ läuft in einem Tab.")
    }

    @Test func aSpaceThatRunsAnActionTakesNoSecondOne() async {
        var a = space("A", .idle)
        a.actions = ["Tests"]
        a.running = "Tests"
        await connect([a])
        model.runAction("Tests", in: model.spaces[0])
        try? await Task.sleep(for: .milliseconds(100))
        #expect(mac.heard.count == 1)
    }

    @Test func aToggleWithoutAnyEffectTimesOut() async {
        await connect()
        model.toggle(model.spaces[0])
        // Keep the connection alive past the toggle timeout.
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(200))
            mac.say(.status(spaces: model.spaces))
        }
        await eventually("timeout") { model.pending.isEmpty }
        #expect(model.banner == "A: keine Antwort vom Mac")
        #expect(model.isConnected)
    }

    @Test func countsAsDisconnectedWithoutStatusButKeepsTheLastState() async {
        await connect()
        // The connection stays open and silent.
        await eventually("status timeout") { !model.isConnected }
        #expect(mac.closed == false)
        #expect(model.spaces.count == 3)
        #expect(model.canToggle == false)
        model.toggle(model.spaces[0])
        #expect(model.pending.isEmpty)

        mac.say(.status(spaces: model.spaces))
        await eventually("back") { model.isConnected }
    }

    @Test func aClosedConnectionIsDisconnectedAtOnce() async {
        await connect()
        mac.close()
        await eventually("closed") { !model.isConnected }
        #expect(model.spaces.count == 3)
    }

    @Test func aVersionMismatchTogglesNothing() async {
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version + 1, host: "Mac mini"))
        mac.say(.status(spaces: [space("A", .off)]))
        await eventually("connected") { model.isConnected }
        #expect(model.mismatchedVersion == DeckProtocol.version + 1)
        #expect(model.canToggle == false)
        model.toggle(model.spaces[0])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(mac.heard == [.hello(version: DeckProtocol.version, host: "iPad mini")])
    }

    @Test func aNewConnectionReplacesTheOldOne() async {
        await connect()
        let second = FakeMac()
        model.accept(second)
        #expect(mac.closed)
        second.say(.hello(version: DeckProtocol.version, host: "MacBook"))
        second.say(.status(spaces: [space("Z", .idle)]))
        await eventually("second") { model.macName == "MacBook" && model.spaces.map(\.space) == ["Z"] }
        // Leftovers of the first connection change nothing.
        mac.say(.status(spaces: []))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.spaces.map(\.space) == ["Z"])
        #expect(model.isConnected)
    }

    // The argument is a label, not the input itself: the test log prints arguments, and
    // a 64 KB line makes GitHub drop the rest of the log.
    @Test(arguments: ["invalid JSON", "oversized line"])
    func invalidInputClosesTheConnection(kind: String) async {
        await connect()
        mac.sayRaw(kind == "invalid JSON"
            ? "{not json}\n"
            : String(repeating: "x", count: DeckProtocol.maxLineBytes + 1))
        await eventually("closed") { mac.closed && !model.isConnected }
    }

    @Test func flashesWhenASpaceNeedsYouOrFinishesAndStopsAgain() async {
        await connect()
        // Nothing flashes for the first list of a connection, whatever it says.
        #expect(model.flashing.isEmpty)
        mac.say(.status(spaces: [space("A", .off), space("B", .blocked), space("C", .idle)]))
        await eventually("flashing") { model.flashing == ["B": .needsYou, "C": .finished] }
        // Keep the connection alive while the flash runs out.
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(150))
            mac.say(.status(spaces: model.spaces))
        }
        await eventually("flash over") { model.flashing.isEmpty }
    }

    @Test func doesNotFlashForChangesThatHappenedWhileDisconnected() async {
        await connect()
        let second = FakeMac()
        model.accept(second)
        second.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        second.say(.status(spaces: [space("A", .blocked), space("B", .idle), space("C", .idle)]))
        await eventually("new list") { model.spaces.first?.state == .blocked }
        #expect(model.flashing.isEmpty)
    }

    @Test func theMacSetsTheLanguageAndItIsRemembered() async {
        var remembered: [Language] = []
        let model = DeckModel(
            deviceName: "iPad mini", toggleTimeout: .milliseconds(300), language: .de,
            rememberLanguage: { remembered.append($0) }
        )
        let mac = FakeMac()
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini", language: .en))
        mac.say(.status(spaces: [space("A", .off)]))
        // The status is a message of its own and may arrive a moment after the hello.
        await eventually("english") { model.language == .en && model.spaces.count == 1 }
        #expect(remembered == [.en])
        guard model.spaces.count == 1 else { return }

        // The timeout banner now comes in English.
        model.toggle(model.spaces[0])
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(150))
            mac.say(.status(spaces: model.spaces))
        }
        await eventually("timeout") { model.banner == "A: no answer from the Mac" }

        // Changed in the Mac's settings while connected: a second hello.
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini", language: .de))
        await eventually("german") { model.language == .de }
        #expect(remembered == [.en, .de])
        // A hello without a language (an older Mac app) changes nothing.
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        mac.say(.status(spaces: [space("B", .off)]))
        await eventually("next status") { model.spaces.map(\.space) == ["B"] }
        #expect(model.language == .de)
    }

    @Test func measuresTheTimeInAStateAgainstTheMacsClock() async {
        // This iPad's clock is five minutes behind the Mac's.
        let padNow = Date(timeIntervalSince1970: 10_000)
        let model = DeckModel(deviceName: "iPad mini", language: .de, wallClock: { padNow })
        let mac = FakeMac()
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        let blocked = SpaceStatus(space: "A", state: .blocked, terminals: 1, agents: [], since: 10_060)
        mac.say(.status(spaces: [blocked, space("B", .idle)], now: 10_300))
        await eventually("connected") { model.isConnected }

        #expect(model.secondsInState(model.spaces[0], at: padNow) == 240)
        #expect(model.secondsInState(model.spaces[0], at: padNow + 60) == 300)
        // The Mac did not see when B became idle.
        #expect(model.secondsInState(model.spaces[1], at: padNow) == nil)

        // A Mac app that sends no time (0.3.x): nothing to measure against.
        mac.say(.status(spaces: [space("C", .busy)]))
        await eventually("next status") { model.spaces.map(\.space) == ["C"] }
        #expect(model.secondsInState(blocked, at: padNow) == nil)
    }

    @Test func reportsWhatHappenedOncePerStatus() async {
        var reported: [[SpaceEvent.Kind]] = []
        let model = DeckModel(
            deviceName: "iPad mini", language: .de, onEvents: { reported.append($0.map(\.kind)) }
        )
        let mac = FakeMac()
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        // What is blocked when the connection starts is not news.
        mac.say(.status(spaces: [space("A", .blocked), space("B", .busy), space("C", .busy)]))
        await eventually("connected") { model.isConnected }
        #expect(reported.isEmpty)

        // Two spaces at once: one report. The same list again: none.
        mac.say(.status(spaces: [space("A", .blocked), space("B", .blocked), space("C", .blocked)]))
        mac.say(.status(spaces: [space("A", .blocked), space("B", .blocked), space("C", .blocked)]))
        mac.say(.status(spaces: [space("A", .blocked), space("B", .blocked), space("C", .idle)]))
        await eventually("C idle") { model.spaces.last?.state == .idle }
        #expect(reported == [[.needsYou, .needsYou]])
    }

    @Test func theChimeIsAValidWavFile() {
        let wav = Chime.wav()
        let samples = Chime.samples()
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<16], as: UTF8.self) == "WAVEfmt ")
        #expect(String(decoding: wav[36..<40], as: UTF8.self) == "data")
        #expect(wav.count == 44 + samples.count * 2)
        // Under half a second, never clipping, silent at the very start.
        #expect(samples.count < Chime.sampleRate / 2)
        #expect(samples.allSatisfy { abs($0) <= 0.6 })
        #expect(samples.first == 0)
    }

    @Test func goesQuietWhenNothingHappensAndWakesOnNewsOrATouch() async {
        await connect()
        // Never, unless asked for.
        try? await Task.sleep(for: .milliseconds(150))
        #expect(model.isQuiet == false)

        model.dimAfter = .milliseconds(250)
        func heartbeat(_ spaces: [SpaceStatus]) { mac.say(.status(spaces: spaces)) }
        var spaces = model.spaces
        // The same states again and again, with a new text: that is nothing happening.
        spaces[2] = SpaceStatus(space: "C", state: .busy, terminals: 1, agents: [
            AgentStatus(address: "t1", agent: "claude-code", status: "working", msg: "Still at it"),
        ])
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(120))
            heartbeat(spaces)
        }
        await eventually("quiet") { model.isQuiet }

        // A touch wakes it, and the wait starts anew.
        model.userDidInteract()
        #expect(model.isQuiet == false)
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(120))
            heartbeat(spaces)
        }
        await eventually("quiet again") { model.isQuiet }

        // So does a space that changes its state.
        spaces[2] = space("C", .blocked)
        heartbeat(spaces)
        await eventually("woken by news") { !model.isQuiet }

        // Without a connection there is nothing to dim for.
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(120))
            heartbeat(spaces)
        }
        await eventually("quiet a third time") { model.isQuiet }
        mac.close()
        await eventually("disconnected") { !model.isConnected }
        await eventually("not quiet") { !model.isQuiet }
    }

    @Test func staysQuietWithinItsHoursWhateverHappensAndWakesOnlyForATouch() async {
        // 23:30 on the device's clock.
        var padNow = QuietHours.date(minuteOfDay: 23 * 60 + 30)
        let model = DeckModel(
            deviceName: "iPad mini", touchWake: .milliseconds(250), language: .de, wallClock: { padNow }
        )
        let mac = FakeMac()
        model.accept(mac)
        mac.say(.hello(version: DeckProtocol.version, host: "Mac mini"))
        mac.say(.status(spaces: [space("A", .off), space("B", .busy)]))
        await eventually("connected") { model.isConnected }
        try? await Task.sleep(for: .milliseconds(400))
        // No hours set: never.
        #expect(model.isQuiet == false)

        model.dimHours = QuietHours(from: 22 * 60, until: 7 * 60)
        await eventually("quiet at night") { model.isQuiet }

        // News does not light up the room.
        mac.say(.status(spaces: [space("A", .off), space("B", .blocked)]))
        await eventually("news arrived") { model.spaces.last?.state == .blocked }
        #expect(model.isQuiet)

        // A touch does, for a while.
        model.userDidInteract()
        #expect(model.isQuiet == false)
        await eventually("quiet again") { model.isQuiet }

        // In the morning the hours are over.
        padNow = QuietHours.date(minuteOfDay: 7 * 60)
        await eventually("bright by day") { !model.isQuiet }

        // And without hours the night is like the day.
        padNow = QuietHours.date(minuteOfDay: 2 * 60)
        await eventually("quiet at two") { model.isQuiet }
        model.dimHours = nil
        #expect(model.isQuiet == false)
    }

    @Test func unknownMessagesAreIgnored() async {
        await connect()
        mac.sayRaw(#"{"type":"future","x":1}"# + "\n")
        mac.say(.status(spaces: [space("A", .busy)]))
        await eventually("still alive") { model.spaces == [space("A", .busy)] }
        #expect(mac.closed == false)
    }
}
