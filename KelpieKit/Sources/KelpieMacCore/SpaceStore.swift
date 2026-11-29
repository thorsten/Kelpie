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
    /// Spaces with a toggle on its way.
    public private(set) var toggling: Set<String> = []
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
    @ObservationIgnored private var observers: [UUID: @MainActor ([SpaceStatus]) -> Void] = [:]

    /// `arrange` turns the alphabetical list of all spaces into what is shown
    /// (hiding, sorting). It runs on every refresh, so a changed setting applies with
    /// the next one.
    public init(
        controller: SpaceController, eventSource: (any HcEventSource)? = nil,
        arrange: @escaping @Sendable ([SpaceStatus]) -> [SpaceStatus] = { $0 }
    ) {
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
                let all = try await controller.spacesWithDetails().map(\.status)
                let names = all.map(\.space)
                if names != allSpaceNames { allSpaceNames = names }
                let current = arrange(all)
                listError = nil
                hasLoaded = true
                if current != spaces {
                    spaces = current
                    for observer in observers.values { observer(current) }
                }
            } catch {
                listError = error.localizedDescription
            }
        } while refreshAgain
    }

    public func toggle(_ space: String, force: Bool) async -> ToggleOutcome {
        toggling.insert(space)
        let outcome = await controller.toggle(space: space, force: force)
        toggling.remove(space)
        await refresh()
        return outcome
    }
}
