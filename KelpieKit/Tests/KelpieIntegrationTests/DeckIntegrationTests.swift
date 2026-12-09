import Foundation
import KelpieKit
import KelpieMacCore
import KelpiePadCore
import Testing

@MainActor
func eventually(_ what: String, within timeout: Duration = .seconds(5), _ condition: () async -> Bool) async {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(20))
    }
    Issue.record("timed out waiting for: \(what)")
}

/// The Mac core and the iPad core, connected over TCP on 127.0.0.1, with a fake `hc`.
@MainActor
final class Deck {
    let hc: FakeHcClient
    let hooks = FakeHookRunner()
    let store: SpaceStore
    let link: DeckLink
    let listener: DeckListener
    let pad: DeckModel
    var states: [String: [SpaceState]] = [:]

    init() async throws {
        hc = FakeHcClient(terminals: [
            HcTerminal(address: "t1", agent: "claude-code", status: "idle", where: "phpMyFAQ / 1"),
            HcTerminal(address: "t9", agent: "zsh", where: "Voltopia / 1"),
            HcTerminal(address: "t3", agent: "claude-code", status: "working", where: "Busy / 1"),
        ])
        let config = SpacesConfig(entries: [
            "phpMyFAQ": .init(actions: [SpaceAction(name: "Tests", run: "composer test")]),
        ])
        store = SpaceStore(
            controller: SpaceController(hc: hc, hooks: hooks, config: { config }),
            arrange: { SpaceStatus.arranged($0, activeFirst: false, actions: { config.actions(for: $0).map(\.name) }) }
        )
        pad = DeckModel(
            deviceName: "iPad mini", statusTimeout: .milliseconds(600), toggleTimeout: .seconds(5),
            language: .de
        )
        listener = try DeckListener(port: 0)
        let pad = pad
        try await listener.start { connection in
            Task { @MainActor in pad.accept(connection) }
        }
        let port = try #require(listener.port)
        link = DeckLink(
            store: store, transport: TCPDeckTransport(port: port), hostName: "Mac mini",
            retryInterval: .milliseconds(100), heartbeatInterval: .milliseconds(150)
        )
        await store.refresh()
    }

    func state(_ space: String) -> SpaceState? {
        pad.spaces.first { $0.space == space }?.state
    }

    /// Records every state the iPad sees for a space, without repeats.
    func record(_ space: String) {
        Task { @MainActor in
            while !Task.isCancelled {
                if let state = self.state(space), self.states[space, default: []].last != state {
                    self.states[space, default: []].append(state)
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
    }
}

/// Holds a device's end of its connection, to pull the cable in a test.
private final class Line: @unchecked Sendable {
    private let lock = NSLock()
    private var connection: (any DeckConnection)?

    func set(_ new: any DeckConnection) {
        lock.withLock { connection = new }
    }

    func cut() {
        lock.withLock { connection }?.close()
    }
}

@Suite(.serialized) @MainActor struct DeckIntegrationTests {
    @Test func toggleTravelsFromTheIPadToHcAndTheStatusComesBack() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("both sides connected") {
            deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini")
        }
        #expect(deck.pad.macName == "Mac mini")
        #expect(deck.pad.spaces.map(\.space) == ["Busy", "phpMyFAQ", "Voltopia"])
        #expect(deck.state("Voltopia") == .off)
        deck.record("Voltopia")

        // Start.
        deck.pad.toggle(try #require(deck.pad.spaces.first { $0.space == "Voltopia" }))
        #expect(deck.pad.pending["Voltopia"] != nil)
        await eventually("Voltopia idle") { deck.state("Voltopia") == .idle && deck.pad.pending.isEmpty }
        #expect(await deck.hc.actions == [.send("t9", "sandbox run claude")])

        // Stop.
        deck.pad.toggle(try #require(deck.pad.spaces.first { $0.space == "Voltopia" }))
        await eventually("Voltopia off") { deck.state("Voltopia") == .off && deck.pad.pending.isEmpty }
        #expect(await deck.hc.actions == [.send("t9", "sandbox run claude"), .send("t9", "/exit")])
        #expect(deck.states["Voltopia"] == [.off, .idle, .off])
        #expect(deck.pad.banner == nil)
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func busyNeedsForce() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini") }
        let busy = try #require(deck.pad.spaces.first { $0.space == "Busy" })

        deck.pad.toggle(busy, force: false)
        await eventually("rejected") { deck.pad.banner != nil }
        #expect(deck.pad.banner == "Busy: Der Agent arbeitet noch. Zum Beenden bitte bestätigen.")
        #expect(await deck.hc.actions.isEmpty)

        deck.pad.toggle(busy, force: true)
        await eventually("stopped") { deck.state("Busy") == .off }
        #expect(await deck.hc.actions == [.interrupt("t3"), .wait("t3"), .send("t3", "/exit")])
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func anInterruptFromTheIPadLeavesTheAgentRunning() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini") }
        await eventually("the Mac said what it can") { deck.pad.macCanInterrupt }
        let busy = try #require(deck.pad.spaces.first { $0.space == "Busy" })

        deck.pad.interrupt(busy)
        await eventually("interrupted") { deck.state("Busy") == .idle && deck.pad.pending.isEmpty }
        #expect(await deck.hc.actions == [.interrupt("t3"), .wait("t3")])
        #expect(deck.pad.banner == nil)
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func stopAllFromTheIPadStopsOnlyWhatIsIdle() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini") }
        await eventually("the Mac said what it can") { deck.pad.macCanStopIdle }
        #expect(deck.pad.idleNames == ["phpMyFAQ"])

        deck.pad.stopIdle(deck.pad.idleNames)
        await eventually("stopped") { deck.state("phpMyFAQ") == .off && deck.pad.pending.isEmpty }
        #expect(await deck.hc.actions == [.send("t1", "/exit")])
        #expect(deck.state("Busy") == .busy)
        #expect(deck.pad.banner == nil)
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func aRestartFromTheIPadStopsAndStartsTheAgent() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini") }
        await eventually("the Mac said what it can") { deck.pad.macCanRestart }
        let idle = try #require(deck.pad.spaces.first { $0.space == "phpMyFAQ" })

        deck.pad.restart(idle)
        #expect(deck.pad.pending["phpMyFAQ"] != nil)
        await eventually("restarted") { deck.pad.pending.isEmpty }
        #expect(await deck.hc.actions == [.send("t1", "/exit"), .send("t1", "sandbox run claude")])
        await eventually("idle again") { deck.state("phpMyFAQ") == .idle }
        #expect(deck.pad.banner == nil)
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func anActionFromTheIPadRunsTheMacsCommand() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.state == .connected(peer: "iPad mini") }
        let faq = try #require(deck.pad.spaces.first { $0.space == "phpMyFAQ" })
        #expect(faq.actions == ["Tests"])
        #expect(deck.pad.spaces.first { $0.space == "Busy" }?.actions == nil)
        await deck.hooks.setDuration(.milliseconds(300))

        deck.pad.runAction("Tests", in: faq)
        await eventually("the iPad sees it run") { deck.pad.spaces.first { $0.space == "phpMyFAQ" }?.running == "Tests" }
        await eventually("done") { deck.pad.note != nil }
        #expect(deck.pad.note == "phpMyFAQ: „Tests“ ist fertig.")
        #expect(await deck.hooks.runs.map(\.command) == ["composer test"])
        #expect(await deck.hc.actions.isEmpty)
        await eventually("no longer running") { deck.pad.spaces.first { $0.space == "phpMyFAQ" }?.running == nil }

        await deck.hooks.setFailure(HookError(command: "composer test", reason: "3 failures"))
        deck.pad.runAction("Tests", in: faq)
        await eventually("failed") { deck.pad.banner != nil }
        #expect(deck.pad.banner == "phpMyFAQ: „Tests“ ist fehlgeschlagen: 3 failures")
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func statusFollowsChangesOnTheMac() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected }
        await deck.hc.setStatus("working", of: "t1")
        await deck.store.refresh()
        await eventually("phpMyFAQ busy") { deck.state("phpMyFAQ") == .busy }
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func theTimeInAStateReachesTheIPad() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected }
        let busy = try #require(deck.pad.spaces.first { $0.space == "Busy" })
        // Busy was working before the Mac app looked, so nobody knows since when.
        #expect(deck.pad.secondsInState(busy, at: Date()) == nil)

        await deck.hc.setStatus("blocked", of: "t3")
        await deck.store.refresh()
        await eventually("Busy blocked") { deck.state("Busy") == .blocked }
        let blocked = try #require(deck.pad.spaces.first { $0.space == "Busy" })
        let seconds = try #require(deck.pad.secondsInState(blocked, at: Date()))
        #expect(seconds <= 2)
        #expect(deck.pad.secondsInState(blocked, at: Date() + 300) ?? 0 >= 300)
    }

    @Test func disconnectIsDetectedAndTheMacReconnectsByItself() async throws {
        let deck = try await Deck()
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected }

        // The Mac app quits.
        deck.link.stop()
        await eventually("iPad sees the disconnect") { !deck.pad.isConnected }
        #expect(deck.pad.spaces.count == 3)

        // The Mac app comes back; the iPad side was never restarted.
        deck.link.start()
        await eventually("reconnected") { deck.pad.isConnected && deck.link.isConnected }
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func theIPadOpensItsPortAnewAndTheMacFindsIt() async throws {
        let deck = try await Deck()
        let port = try #require(deck.listener.port)
        deck.link.start()
        await eventually("connected") { deck.pad.isConnected && deck.link.isConnected }

        // An open connection survives a new port.
        deck.listener.reopen()
        try await Task.sleep(for: .milliseconds(500))
        #expect(deck.pad.isConnected && deck.link.isConnected)

        // The cable is pulled; the iPad app comes back from the background later.
        deck.link.stop()
        await eventually("iPad sees the disconnect") { !deck.pad.isConnected }
        deck.listener.reopen()
        deck.listener.reopen()
        #expect(deck.listener.port == port)

        deck.link.start()
        await eventually("reconnected") { deck.pad.isConnected && deck.link.isConnected }
        deck.link.stop()
        deck.listener.stop()
    }

    @Test func aStoppedListenerStaysClosed() async throws {
        let listener = try DeckListener(port: 0, retryInterval: 0.05)
        try await listener.start { $0.close() }
        let port = try #require(listener.port)
        listener.stop()
        listener.reopen()
        try await Task.sleep(for: .milliseconds(300))
        await #expect(throws: (any Error).self) {
            _ = try await TCPDeckTransport(port: port).connect()
        }
    }

    @Test func theLanguageSetOnTheMacReachesTheIPad() async throws {
        let deck = try await Deck()
        let port = try #require(deck.listener.port)
        var language = Language.en
        let link = DeckLink(
            store: deck.store, transport: TCPDeckTransport(port: port), hostName: "Mac mini",
            retryInterval: .milliseconds(100), heartbeatInterval: .milliseconds(150),
            language: { language }
        )
        link.start()
        await eventually("connected in English") { deck.pad.isConnected && deck.pad.language == .en }
        language = .de
        link.languageChanged()
        await eventually("switched to German") { deck.pad.language == .de }
        #expect(link.state == .connected(peer: "iPad mini"))
        link.stop()
        deck.listener.stop()
    }

    @Test func theMacLearnsThatAnIPhoneIsOnTheCable() async throws {
        let deck = try await Deck()
        let phone = DeckModel(deviceName: "iPhone", deviceKind: DeckProtocol.devicePhone, language: .de)
        let listener = try DeckListener(port: 0)
        try await listener.start { connection in
            Task { @MainActor in phone.accept(connection) }
        }
        let link = DeckLink(
            store: deck.store, transport: TCPDeckTransport(port: try #require(listener.port)), hostName: "Mac mini",
            retryInterval: .milliseconds(100), heartbeatInterval: .milliseconds(150)
        )
        #expect(link.peerDevice == nil)
        link.start()
        await eventually("connected") { phone.isConnected && link.state == .connected(peer: "iPhone") }
        #expect(link.peerDevice == DeckProtocol.devicePhone)
        // The same list as an iPad gets.
        #expect(phone.spaces.map(\.space) == deck.store.spaces.map(\.space))
        link.stop()
        await eventually("forgotten") { link.peerDevice == nil }
        listener.stop()
        deck.listener.stop()
    }

    @Test func twoDevicesShowTheSameBoardAndEitherCanToggle() async throws {
        let deck = try await Deck()
        let phone = DeckModel(
            deviceName: "iPhone", deviceKind: DeckProtocol.devicePhone, statusTimeout: .milliseconds(600),
            toggleTimeout: .seconds(5), language: .de
        )
        let phoneListener = try DeckListener(port: 0)
        let phoneLine = Line()
        try await phoneListener.start { connection in
            phoneLine.set(connection)
            Task { @MainActor in phone.accept(connection) }
        }
        let link = DeckLink(
            store: deck.store,
            transport: CombinedTransport(
                primary: TCPDeckTransport(port: try #require(deck.listener.port)),
                secondary: TCPDeckTransport(port: try #require(phoneListener.port)),
                useSecondary: { true }
            ),
            hostName: "Mac mini", retryInterval: .milliseconds(100), heartbeatInterval: .milliseconds(150)
        )
        link.start()
        await eventually("both connected") {
            deck.pad.isConnected && phone.isConnected && link.peers.compactMap(\.name).count == 2
        }
        #expect(link.peers.map(\.name) == ["iPad mini", "iPhone"])
        #expect(link.peers.map(\.device) == [nil, DeckProtocol.devicePhone])
        #expect(link.state == .connected(peer: "iPad mini"))
        #expect(phone.spaces == deck.pad.spaces)

        // A tap on the phone: the Mac starts the agent, and both devices see it.
        let voltopia = try #require(phone.spaces.first { $0.space == "Voltopia" })
        phone.toggle(voltopia)
        await eventually("both show it running") {
            deck.state("Voltopia") == .idle && phone.spaces.first { $0.space == "Voltopia" }?.state == .idle
        }
        // The answer went to the device that asked.
        await eventually("phone no longer waits") { phone.pending["Voltopia"] == nil }
        #expect(deck.pad.banner == nil && phone.banner == nil)

        // One device goes; the other is still served.
        phoneListener.stop()
        phoneLine.cut()
        await eventually("phone gone") { link.peers.map(\.name) == ["iPad mini"] }
        deck.pad.toggle(try #require(deck.pad.spaces.first { $0.space == "Voltopia" }))
        await eventually("stopped from the iPad") { deck.state("Voltopia") == .off }

        link.stop()
        #expect(link.peers.isEmpty && link.state == .stopped)
        deck.listener.stop()
    }

    @Test func theMacKeepsSearchingWhileNobodyListens() async throws {
        let deck = try await Deck()
        let port = try #require(deck.listener.port)
        deck.listener.stop()
        try await Task.sleep(for: .milliseconds(100))
        let link = DeckLink(
            store: deck.store, transport: TCPDeckTransport(port: port), hostName: "Mac mini",
            retryInterval: .milliseconds(50), heartbeatInterval: .milliseconds(150)
        )
        link.start()
        try await Task.sleep(for: .milliseconds(300))
        #expect(link.state == .searching)

        // The iPad app starts later, on the same port.
        let listener = try DeckListener(port: port)
        let pad = deck.pad
        try await listener.start { connection in Task { @MainActor in pad.accept(connection) } }
        await eventually("connected") { link.isConnected && pad.isConnected }
        link.stop()
        listener.stop()
    }
}
