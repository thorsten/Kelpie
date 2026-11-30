import Foundation
import KelpieKit
import Observation

/// The Mac app's view of the spaces (SPEC.md 5.7): polls `hc ls`, publishes changes,
/// and runs toggles. The menu and the connection to the iPad both read from here.
@MainActor
@Observable
public final class SpaceStore {
    /// The spaces to show: arranged, and without the hidden ones.
    public private(set) var spaces: [SpaceStatus] = []
    /// Every space of `hc ls` by name, hidden ones included, for the settings.
    public private(set) var allSpaceNames: [String] = []
    /// Why the last `hc ls` failed, nil while it works.
    public private(set) var listError: String?
    /// The same for showing in the user's language, when Kelpie has words for it.
    public private(set) var listProblem: SpaceProblem?
    /// Spaces with a toggle on its way.
    public private(set) var toggling: Set<String> = []
    /// Hooks and actions that failed, the latest last: one note per space for its hooks
    /// and one per action. Each stays until the same thing succeeds or it is dismissed.
    public private(set) var hookFailures: [HookFailure] = []
    /// The action that runs for a space right now, by the space's name.
    public private(set) var runningActions: [String: String] = [:]
    /// Whether `hc ls` has answered at least once.
    public private(set) var hasLoaded = false

    public static let fastPoll: Duration = .seconds(1)
    public static let slowPoll: Duration = .seconds(5)
    /// `hc events` sends a heartbeat every 15 s; silence beyond this means it is gone.
    public static let eventSilence: Duration = .seconds(20)
    public static let eventRestartDelay: Duration = .seconds(5)

    @ObservationIgnored private let controller: SpaceController
    @ObservationIgnored private let eventSource: (any HcEventSource)?
    @ObservationIgnored private let arrange: @Sendable ([SpaceStatus]) -> [SpaceStatus]
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var lastEventLine: ContinuousClock.Instant?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private let now: @Sendable () -> Date
    /// The state each space was last seen in, and when it entered it (nil: not seen).
    @ObservationIgnored private var stamps: [String: (state: SpaceState, since: Int?)] = [:]
    /// The list of the last refresh, before the running actions were written into it.
    @ObservationIgnored private var arranged: [SpaceStatus] = []
    @ObservationIgnored private var observers: [UUID: @MainActor ([SpaceStatus]) -> Void] = [:]

    /// `arrange` turns the alphabetical list of all spaces into what is shown
    /// (hiding, sorting). It runs on every refresh, so a changed setting applies with
    /// the next one. `now` is the clock the state changes are stamped with.
    public init(
        controller: SpaceController, eventSource: (any HcEventSource)? = nil,
        arrange: @escaping @Sendable ([SpaceStatus]) -> [SpaceStatus] = { $0 },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.now = now
        self.controller = controller
        self.eventSource = eventSource
        self.arrange = arrange
    }

    /// Called with the new list whenever it changes.
    @discardableResult
    public func observe(_ observer: @escaping @MainActor ([SpaceStatus]) -> Void) -> UUID {
        let id = UUID()
        observers[id] = observer
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    public func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: self.eventsAlive ? Self.slowPoll : Self.fastPoll)
            }
        }
        guard let eventSource else { return }
        eventTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    for try await line in eventSource.lines() {
                        guard let self else { return }
                        self.lastEventLine = .now
                        if line.triggersRefresh { await self.refresh() }
                    }
                } catch {
                    // Polling carries on at the fast interval; try again below.
                }
                self?.lastEventLine = nil
                try? await Task.sleep(for: Self.eventRestartDelay)
            }
        }
    }

    public func stop() {
        pollTask?.cancel()
        eventTask?.cancel()
        pollTask = nil
        eventTask = nil
    }

    private var eventsAlive: Bool {
        guard let lastEventLine else { return false }
        return ContinuousClock.now - lastEventLine < Self.eventSilence
    }

    /// Runs `hc ls` once; calls that arrive meanwhile are folded into one more run.
    public func refresh() async {
        if isRefreshing {
            refreshAgain = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            do {
                let all = stamped(try await controller.spacesWithDetails().map(\.status))
                let names = all.map(\.space)
                if names != allSpaceNames { allSpaceNames = names }
                arranged = arrange(all)
                listError = nil
                listProblem = nil
                hasLoaded = true
                publish()
            } catch {
                listError = error.localizedDescription
                listProblem = SpaceProblem(error)
            }
        } while refreshAgain
    }

    /// Makes the arranged list, with what runs right now, the list that is shown.
    private func publish() {
        let current = arranged.map { space in
            var space = space
            space.running = runningActions[space.space]
            return space
        }
        if current != spaces {
            spaces = current
            for observer in observers.values { observer(current) }
        }
    }

    /// Runs an action of a space that is shown and lists it. The space says so in
    /// `running` for as long as it takes; a failure leaves a note with the output.
    public func runAction(_ action: String, in space: String) async -> ToggleOutcome {
        guard let shown = spaces.first(where: { $0.space == space }) else {
            return ToggleOutcome(failure: SpaceError.unknownSpace(space))
        }
        guard shown.actions?.contains(action) == true else {
            return ToggleOutcome(failure: SpaceError.unknownAction(space: space, action: action))
        }
        if let running = runningActions[space] {
            return ToggleOutcome(failure: SpaceError.actionRunning(space: space, running: running))
        }
        runningActions[space] = action
        publish()
        let outcome = await controller.runAction(action, space: space)
        runningActions[space] = nil
        let id = HookFailure(space: space, action: action, command: "", output: [], date: now()).id
        if let error = outcome.hookError {
            hookFailures.removeAll { $0.id == id }
            hookFailures.append(HookFailure(
                space: space, action: action, command: error.command, output: error.output, date: now()
            ))
        } else if outcome.ok {
            hookFailures.removeAll { $0.id == id }
        }
        publish()
        return outcome
    }

    /// Settles `since` for every space. A space that stays in its state keeps the time
    /// it has, so the time does not jump when a second agent joins in. A space seen in
    /// a state for the first time takes the time `hc` gave; without one it takes the
    /// time of this refresh, or none in the first list, where the change was not seen.
    private func stamped(_ all: [SpaceStatus]) -> [SpaceStatus] {
        let isFirstList = !hasLoaded
        let time = Int(now().timeIntervalSince1970)
        var next: [String: (state: SpaceState, since: Int?)] = [:]
        let result = all.map { space in
            var space = space
            if let known = stamps[space.space], known.state == space.state {
                space.since = known.since ?? space.since
            } else if space.since == nil, !isFirstList, space.state != .off {
                space.since = time
            }
            next[space.space] = (space.state, space.since)
            return space
        }
        stamps = next
        return result
    }

    /// Starts a shown space with its usual agent and never stops one (see
    /// `SpaceController.start`). For the Shortcuts app.
    public func start(_ space: String) async -> ToggleOutcome {
        guard spaces.contains(where: { $0.space == space }) else {
            return ToggleOutcome(failure: SpaceError.unknownSpace(space))
        }
        toggling.insert(space)
        let outcome = await controller.start(space: space)
        toggling.remove(space)
        noteHook(of: outcome, for: space)
        await refresh()
        return outcome
    }

    /// Stops a shown space that is idle and never starts one; a space that works or
    /// waits for someone is refused, since nobody is there to confirm. For the
    /// Shortcuts app.
    public func stopIfIdle(_ space: String) async -> ToggleOutcome {
        guard spaces.contains(where: { $0.space == space }) else {
            return ToggleOutcome(failure: SpaceError.unknownSpace(space))
        }
        return await stop(space, interrupting: [])
    }

    /// Starts a space that is shown with one of the agents it lists (see
    /// `SpaceController.start`).
    public func start(_ space: String, with agent: String) async -> ToggleOutcome {
        guard let shown = spaces.first(where: { $0.space == space }) else {
            return ToggleOutcome(failure: SpaceError.unknownSpace(space))
        }
        guard shown.starters?.contains(agent) == true else {
            return ToggleOutcome(failure: SpaceError.unknownAgent(space: space, agent: agent))
        }
        toggling.insert(space)
        let outcome = await controller.start(space: space, with: agent)
        toggling.remove(space)
        noteHook(of: outcome, for: space)
        await refresh()
        return outcome
    }

    /// Stops a space and starts it again (see `SpaceController.restart`).
    public func restart(_ space: String, force: Bool) async -> ToggleOutcome {
        toggling.insert(space)
        let outcome = await controller.restart(space: space, force: force)
        toggling.remove(space)
        noteHook(of: outcome, for: space)
        await refresh()
        return outcome
    }

    /// Interrupts the working agents of a space and leaves them running.
    public func interrupt(_ space: String) async -> ToggleOutcome {
        toggling.insert(space)
        let outcome = await controller.interrupt(space: space)
        toggling.remove(space)
        await refresh()
        return outcome
    }

    /// Stops each of the named spaces that is shown and idle by the time its turn
    /// comes, one after the other. A space that works or waits for a person by then,
    /// or that is gone, is left alone and is no failure. For "stop all ready spaces",
    /// where the names are the ones the user was shown.
    public func stopIdle(_ names: [String]) async -> ToggleOutcome {
        // The controller looks again before it stops; this keeps out what is hidden,
        // gone or was never idle.
        let wanted = names.filter { name in spaces.contains { $0.space == name && $0.state == .idle } }
        toggling.formUnion(wanted)
        var stopped: [String] = []
        var problems: [SpaceProblem] = []
        let leftAlone: Set<String> = [
            SpaceProblem.Code.busy.rawValue, SpaceProblem.Code.blocked.rawValue,
            SpaceProblem.Code.unknownSpace.rawValue,
        ]
        for name in wanted {
            let outcome = await controller.stop(space: name, interrupting: [])
            toggling.remove(name)
            noteHook(of: outcome, for: name)
            if outcome.ok {
                stopped.append(name)
            } else if !leftAlone.contains(outcome.problem?.code ?? "") {
                var problem = outcome.problem
                    ?? SpaceProblem(.hcFailed, message: outcome.message, detail: outcome.message)
                problem.space = name
                problems.append(problem)
            }
        }
        await refresh()
        guard problems.isEmpty else {
            return ToggleOutcome(SpaceProblem(
                .stopIdlePartial,
                message: "not every space was stopped: "
                    + problems.map { "\($0.space ?? "?"): \($0.message)" }.joined(separator: "; "),
                parts: problems
            ))
        }
        return ToggleOutcome(
            ok: true,
            message: stopped.isEmpty ? "no idle space to stop" : "stopped \(stopped.joined(separator: ", "))"
        )
    }

    /// Stops a space without ever starting it (see `SpaceController.stop`).
    public func stop(_ space: String, interrupting: Set<SpaceState>) async -> ToggleOutcome {
        toggling.insert(space)
        let outcome = await controller.stop(space: space, interrupting: interrupting)
        toggling.remove(space)
        noteHook(of: outcome, for: space)
        await refresh()
        return outcome
    }

    public func toggle(_ space: String, force: Bool) async -> ToggleOutcome {
        toggling.insert(space)
        let outcome = await controller.toggle(space: space, force: force)
        toggling.remove(space)
        noteHook(of: outcome, for: space)
        await refresh()
        return outcome
    }

    /// Keeps a failed hook's output for the menu, whoever asked for the toggle (the
    /// menu, the iPad, a notification). A success clears the space's older note; a
    /// failure for another reason leaves it.
    private func noteHook(of outcome: ToggleOutcome, for space: String) {
        // The notes of the space's actions are not about its hooks.
        if let error = outcome.hookError {
            hookFailures.removeAll { $0.space == space && $0.action == nil }
            hookFailures.append(HookFailure(space: space, command: error.command, output: error.output, date: now()))
        } else if outcome.ok {
            hookFailures.removeAll { $0.space == space && $0.action == nil }
        }
    }

    /// Removes the note about a space's failed hook.
    public func dismissHookFailure(of space: String) {
        hookFailures.removeAll { $0.space == space && $0.action == nil }
    }

    /// Removes one note, of a hook or of an action.
    public func dismiss(_ failure: HookFailure) {
        hookFailures.removeAll { $0.id == failure.id }
    }
}
