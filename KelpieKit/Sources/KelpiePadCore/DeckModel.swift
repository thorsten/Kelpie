import Foundation
import KelpieKit
import Observation

/// Everything the button grid shows (SPEC.md 6). Fed by the one connection from the Mac.
@MainActor
@Observable
public final class DeckModel {
    public struct Pending: Sendable, Equatable {
        public var id: String
        /// The state when the button was tapped; the "…" ends when it changes.
        public var stateAtTap: SpaceState
        var deadline: ContinuousClock.Instant
        /// A restart passes through other states on its way; its "…" ends with the
        /// Mac's `result`, not with the first change.
        var endsWithResult = false
    }

    /// As delivered by the Mac. Kept after a disconnect, so the last state stays visible.
    public private(set) var spaces: [SpaceStatus] = []
    public private(set) var isConnected = false
    public private(set) var macName: String?
    /// The Mac's protocol version when it differs from ours; nothing is toggled then.
    public private(set) var mismatchedVersion: Int?
    public private(set) var pending: [String: Pending] = [:]
    /// The latest problem, shown as a banner until dismissed.
    public var banner: String?
    /// The latest good news (an action that is done), shown for a short while.
    public var note: String?
    /// The language of the user interface. The Mac sets it in `hello`; until the first
    /// connection it is what the app was started with.
    public private(set) var language: Language
    /// Spaces whose button should draw attention right now, and why.
    public private(set) var flashing: [String: SpaceEvent.Kind] = [:]

    /// After how long without news or a touch the screen may be dimmed; nil for never.
    /// A setting of the app.
    public var dimAfter: Duration? {
        didSet { updateQuiet() }
    }
    /// Hours of the day in which the screen stays dimmed whatever the spaces do; nil
    /// for none. Only a touch wakes it then, for `touchWake`. A setting of the app.
    public var dimHours: QuietHours? {
        didSet { updateQuiet() }
    }
    /// True while connected when the screen should be dimmed: nothing happened for
    /// `dimAfter` (no space changed its state and nobody touched the screen), or it is
    /// within `dimHours` and nobody touched the screen for `touchWake`.
    public private(set) var isQuiet = false

    public var activeCount: Int { spaces.filter { $0.state != .off }.count }
    public var canToggle: Bool { isConnected && mismatchedVersion == nil }
    /// Whether the connected Mac can interrupt an agent without stopping it (its
    /// `hello` says so; a Mac app before 0.4.5 cannot).
    public private(set) var macCanInterrupt = false
    /// Whether the connected Mac can stop all idle spaces at once (from 0.4.6).
    public private(set) var macCanStopIdle = false
    /// Whether the connected Mac can restart a space with one message (from 0.4.8).
    public private(set) var macCanRestart = false
    /// The spaces "stop all" would stop right now.
    public var idleNames: [String] { SpaceStatus.idleNames(in: spaces) }

    @ObservationIgnored private let deviceName: String
    /// What this device is, for the Mac's menu: `DeckProtocol.devicePhone` or `devicePad`.
    @ObservationIgnored private let deviceKind: String?
    @ObservationIgnored private let rememberLanguage: @MainActor (Language) -> Void
    @ObservationIgnored private let statusTimeout: Duration
    @ObservationIgnored private let toggleTimeout: Duration
    @ObservationIgnored private let restartTimeout: Duration
    @ObservationIgnored private var connection: (any DeckConnection)?
    @ObservationIgnored private var connectionID = 0
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var lastStatus: ContinuousClock.Instant?
    @ObservationIgnored private let flashDuration: Duration
    @ObservationIgnored private var flashDeadlines: [String: ContinuousClock.Instant] = [:]
    /// False until the first `status` of a connection: what changed while nobody was
    /// connected is not news.
    @ObservationIgnored private var hasStatusOnThisConnection = false
    /// The last time a space changed its state, a connection began or the screen was touched.
    @ObservationIgnored private var lastActivity = ContinuousClock.now
    /// The last time the screen was touched.
    @ObservationIgnored private var lastTouch = ContinuousClock.now
    /// How long a touch keeps the screen bright within `dimHours`.
    @ObservationIgnored private let touchWake: Duration
    @ObservationIgnored private var noteDeadline: ContinuousClock.Instant?
    @ObservationIgnored private let noteDuration: Duration
    /// The actions asked for and not yet answered, by the id of the request.
    @ObservationIgnored private var actionRequests: [String: (space: String, name: String, typed: Bool)] = [:]
    /// Ids of requests that were for several spaces at once.
    @ObservationIgnored private var groupRequests: Set<String> = []
    @ObservationIgnored private let wallClock: @MainActor () -> Date
    @ObservationIgnored private let onEvents: @MainActor ([SpaceEvent]) -> Void
    /// How far the Mac's clock is ahead of this device's, from the latest `status`.
    /// Nil when the Mac sent no time. Not observed: it wobbles with every heartbeat.
    @ObservationIgnored private var macClockAhead: TimeInterval?

    public init(
        deviceName: String,
        deviceKind: String? = nil,
        statusTimeout: Duration = DeckProtocol.statusTimeout,
        toggleTimeout: Duration = DeckProtocol.toggleTimeout,
        restartTimeout: Duration = DeckProtocol.restartTimeout,
        flashDuration: Duration = .seconds(6),
        noteDuration: Duration = .seconds(6),
        touchWake: Duration = .seconds(60),
        language: Language = .system,
        rememberLanguage: @escaping @MainActor (Language) -> Void = { _ in },
        wallClock: @escaping @MainActor () -> Date = { Date() },
        onEvents: @escaping @MainActor ([SpaceEvent]) -> Void = { _ in }
    ) {
        self.onEvents = onEvents
        self.noteDuration = noteDuration
        self.touchWake = touchWake
        self.wallClock = wallClock
        self.language = language
        self.rememberLanguage = rememberLanguage
        self.flashDuration = flashDuration
        self.deviceName = deviceName
        self.deviceKind = deviceKind
        self.statusTimeout = statusTimeout
        self.toggleTimeout = toggleTimeout
        self.restartTimeout = restartTimeout
    }

    /// Takes over a new connection from the Mac. There is exactly one: a new one
    /// replaces the old one.
    public func accept(_ newConnection: any DeckConnection) {
        connection?.close()
        readTask?.cancel()
        connection = newConnection
        connectionID += 1
        let id = connectionID
        lastStatus = nil
        mismatchedVersion = nil
        hasStatusOnThisConnection = false
        macCanInterrupt = false
        macCanStopIdle = false
        macCanRestart = false
        startWatchdog()
        readTask = Task { [weak self] in
            var framer = LineFramer()
            do {
                for try await chunk in newConnection.incoming {
                    // Oversized lines and invalid JSON throw and thereby close the connection.
                    for message in try framer.messages(from: chunk) {
                        self?.handle(message, connectionID: id)
                    }
                }
            } catch {
                // Treated like a closed connection.
            }
            newConnection.close()
            self?.connectionEnded(id)
        }
    }

    private func connectionEnded(_ id: Int) {
        guard id == connectionID else { return }
        connection = nil
        lastStatus = nil
        isConnected = false
        // Whether a toggle on its way still arrived is unknown; the next status shows it.
        pending.removeAll()
        // An action's result will not come any more; the Mac keeps a failure's output.
        actionRequests.removeAll()
    }

    private func handle(_ message: DeckMessage, connectionID id: Int) {
        guard id == connectionID else { return }
        switch message {
        case let .hello(version, host, wanted, can, _):
            macCanInterrupt = can.contains(DeckProtocol.canInterrupt)
            macCanStopIdle = can.contains(DeckProtocol.canStopIdle)
            macCanRestart = can.contains(DeckProtocol.canRestart)
            if let wanted, wanted != language {
                language = wanted
                rememberLanguage(wanted)
            }
            macName = host
            mismatchedVersion = version == DeckProtocol.version ? nil : version
            send(.hello(version: DeckProtocol.version, host: deviceName, device: deviceKind))
        case let .status(newSpaces, macNow):
            macClockAhead = macNow.map { TimeInterval($0) - wallClock().timeIntervalSince1970 }
            if hasStatusOnThisConnection {
                let events = SpaceEvent.events(from: spaces, to: newSpaces)
                for event in events {
                    flashing[event.space.space] = event.kind
                    flashDeadlines[event.space.space] = .now + flashDuration
                }
                // For the sound; called once per `status`, however many spaces changed.
                if !events.isEmpty { onEvents(events) }
            }
            hasStatusOnThisConnection = true
            // A new text under the same state is no reason to light up the room.
            func states(_ list: [SpaceStatus]) -> [String: SpaceState] {
                Dictionary(list.map { ($0.space, $0.state) }, uniquingKeysWith: { first, _ in first })
            }
            if states(newSpaces) != states(spaces) || !isConnected { noteActivity(touch: false) }
            spaces = newSpaces
            lastStatus = .now
            isConnected = true
            for space in newSpaces {
                if let waiting = pending[space.space], !waiting.endsWithResult,
                   waiting.stateAtTap != space.state {
                    pending[space.space] = nil
                }
            }
            for name in pending.keys where !newSpaces.contains(where: { $0.space == name }) {
                pending[name] = nil
            }
        case let .result(id, ok, text, problem):
            if let request = actionRequests.removeValue(forKey: id) {
                noteActivity(touch: false)
                if ok {
                    note = "\(request.space): " + (request.typed
                        ? Wording.actionTyped(request.name, language)
                        : Wording.actionDone(request.name, language))
                    noteDeadline = .now + noteDuration
                } else {
                    banner = "\(request.space): " + (problem?.text(language) ?? text)
                }
                return
            }
            let waiting = pending.filter { $0.value.id == id }.map(\.key)
            if ok {
                for name in waiting where pending[name]?.endsWithResult == true { pending[name] = nil }
            }
            guard !ok, let space = waiting.first else { return }
            for name in waiting { pending[name] = nil }
            // In the user's language when the Mac said what kind of problem it is.
            let reason = problem?.text(language) ?? text
            // A request for several spaces names the spaces in its text.
            banner = groupRequests.remove(id) != nil ? reason : "\(space): \(reason)"
        case .toggle, .interrupt, .stopIdle, .restart, .action, .start:
            // Only the iPad sends these.
            break
        }
    }

    private func send(_ message: DeckMessage) {
        guard let connection else { return }
        Task { try? await connection.send(DeckCodec.encode(message)) }
    }

    /// A touch anywhere on the screen: ends the quiet and starts the wait anew.
    public func userDidInteract() {
        noteActivity()
    }

    /// Something happened. News from the Mac is no touch: within `dimHours` it leaves
    /// the screen dark.
    private func noteActivity(touch: Bool = true) {
        lastActivity = .now
        if touch { lastTouch = .now }
        updateQuiet()
    }

    private func updateQuiet() {
        let now = ContinuousClock.now
        let idle = dimAfter.map { now - lastActivity > $0 } ?? false
        let night = dimHours.map { $0.contains(wallClock()) && now - lastTouch > touchWake } ?? false
        let quiet = isConnected && (idle || night)
        if quiet != isQuiet { isQuiet = quiet }
    }

    /// The second choice for a working space: interrupt its agents, which stay. The
    /// "…" ends like a toggle's, when the state changes.
    public func interrupt(_ space: SpaceStatus) {
        noteActivity()
        guard canToggle, macCanInterrupt, pending[space.space] == nil else { return }
        let id = UUID().uuidString
        pending[space.space] = Pending(id: id, stateAtTap: space.state, deadline: .now + toggleTimeout)
        send(.interrupt(id: id, space: space.space))
    }

    /// Runs one of the actions the Mac listed for the space. The space says in
    /// `running` that it runs; the Mac's `result` brings a short note or the problem.
    public func runAction(_ name: String, in space: SpaceStatus) {
        noteActivity()
        guard canToggle, space.actions?.contains(name) == true, space.running == nil,
              !actionRequests.values.contains(where: { $0.space == space.space })
        else { return }
        let id = UUID().uuidString
        actionRequests[id] = (space.space, name, space.typed?.contains(name) == true)
        send(.action(id: id, space: space.space, name: name))
    }

    /// Starts a space that is off with one of the agents the Mac listed for it. The
    /// "…" ends like a toggle's, when the state changes or the Mac reports a problem.
    public func start(_ space: SpaceStatus, with name: String) {
        noteActivity()
        guard canToggle, space.state == .off, space.starters?.contains(name) == true,
              pending[space.space] == nil
        else { return }
        let id = UUID().uuidString
        pending[space.space] = Pending(id: id, stateAtTap: space.state, deadline: .now + toggleTimeout)
        send(.start(id: id, space: space.space, name: name))
    }

    /// Stops the space and starts it again. The caller has asked for confirmation
    /// before passing `force`. The "…" stays until the Mac reports the result.
    public func restart(_ space: SpaceStatus, force: Bool = false) {
        noteActivity()
        guard canToggle, macCanRestart, pending[space.space] == nil else { return }
        let id = UUID().uuidString
        pending[space.space] = Pending(
            id: id, stateAtTap: space.state, deadline: .now + restartTimeout, endsWithResult: true
        )
        send(.restart(id: id, space: space.space, force: force))
    }

    /// Stops the named spaces, which the caller has shown and had confirmed; the Mac
    /// stops each only if it is still idle. Every one of them shows "…" until its
    /// state changes.
    public func stopIdle(_ names: [String]) {
        noteActivity()
        let wanted = spaces.filter { names.contains($0.space) && pending[$0.space] == nil }
        guard canToggle, macCanStopIdle, !wanted.isEmpty else { return }
        let id = UUID().uuidString
        groupRequests.insert(id)
        for space in wanted {
            pending[space.space] = Pending(id: id, stateAtTap: space.state, deadline: .now + toggleTimeout)
        }
        send(.stopIdle(id: id, spaces: wanted.map(\.space)))
    }

    /// For how many seconds the space has been in its state at `date` (a time of this
    /// device's clock). Nil when the Mac did not see the change or sent no time.
    public func secondsInState(_ space: SpaceStatus, at date: Date) -> Int? {
        guard let since = space.since, let macClockAhead else { return nil }
        return max(0, Int((date.timeIntervalSince1970 + macClockAhead).rounded()) - since)
    }

    /// A tap on a button. The caller has asked for confirmation before passing `force`.
    public func toggle(_ space: SpaceStatus, force: Bool = false) {
        noteActivity()
        guard canToggle, pending[space.space] == nil else { return }
        let id = UUID().uuidString
        pending[space.space] = Pending(id: id, stateAtTap: space.state, deadline: .now + toggleTimeout)
        send(.toggle(id: id, space: space.space, force: force))
    }

    /// Checks the two deadlines of the protocol: 6 s without `status`, 30 s per toggle.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                self?.checkDeadlines()
            }
        }
    }

    private func checkDeadlines() {
        let now = ContinuousClock.now
        if isConnected, let lastStatus, now - lastStatus > statusTimeout {
            isConnected = false
        }
        updateQuiet()
        if let noteDeadline, now > noteDeadline {
            self.noteDeadline = nil
            note = nil
        }
        for (space, deadline) in flashDeadlines where now > deadline {
            flashDeadlines[space] = nil
            flashing[space] = nil
        }
        for (space, waiting) in pending where now > waiting.deadline {
            pending[space] = nil
            banner = "\(space): " + language.pick("keine Antwort vom Mac", "no answer from the Mac")
        }
    }
}
