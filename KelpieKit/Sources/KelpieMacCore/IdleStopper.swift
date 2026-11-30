import Foundation
import KelpieKit
import Observation

/// Stops the agents of spaces that have been idle for longer than the configuration
/// allows (SPEC.md 5.3). It never interrupts: a space that works or waits for someone
/// is left alone, and so is one that starts to work in the moment of the stop.
@MainActor
@Observable
public final class IdleStopper {
    /// What the menu says about a space that was stopped this way.
    public struct Note: Identifiable, Equatable, Sendable {
        public let space: String
        /// The limit that applied, in hours.
        public let hours: Int
        public let date: Date

        public var id: String { space }
    }

    /// One note per space, oldest first. A note goes when its space runs again or is
    /// gone, or when it is dismissed.
    public private(set) var notes: [Note] = []

    @ObservationIgnored private let store: SpaceStore
    @ObservationIgnored private let hours: @MainActor (String) -> Int?
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Since when a space is idle, for those the list gives no time for.
    @ObservationIgnored private var firstSeenIdle: [String: Date] = [:]
    /// The idle time a stop was tried for, so a stop that failed is not tried again
    /// every minute; a new idle time is a new try.
    @ObservationIgnored private var tried: [String: Date] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    /// `hours` gives the limit for a space, nil for none.
    public init(
        store: SpaceStore, hours: @escaping @MainActor (String) -> Int?,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.hours = hours
        self.now = now
    }

    /// Looks at the spaces now and then, for as long as the app runs.
    public func start(every interval: Duration = .seconds(60)) {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                _ = await self?.check()
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }

    public func dismiss(_ space: String) {
        notes.removeAll { $0.space == space }
    }

    /// Stops every shown space that has been idle for its limit or longer. Returns the
    /// names of those it stopped.
    @discardableResult
    public func check() async -> [String] {
        let time = now()
        let spaces = store.spaces
        let idle = Set(spaces.filter { $0.state == .idle }.map(\.space))
        firstSeenIdle = firstSeenIdle.filter { idle.contains($0.key) }
        tried = tried.filter { idle.contains($0.key) }
        // A space that runs again, or is no longer listed, needs no note.
        notes.removeAll { note in spaces.first { $0.space == note.space }?.state != .off }

        var stopped: [String] = []
        for space in spaces where space.state == .idle {
            let name = space.space
            let since: Date
            if let seconds = space.since {
                since = Date(timeIntervalSince1970: TimeInterval(seconds))
            } else {
                // Idle since before anyone looked: count from the first look.
                since = firstSeenIdle[name] ?? time
                firstSeenIdle[name] = since
            }
            guard let limit = hours(name), limit > 0,
                  time.timeIntervalSince(since) >= TimeInterval(limit) * 3600,
                  // Not under a toggle, and not while the space's action may need what
                  // a `down` hook tears down.
                  space.running == nil, !store.toggling.contains(name),
                  tried[name] != since
            else { continue }
            tried[name] = since
            // Interrupts nothing: an agent that started to work meanwhile refuses it.
            let outcome = await store.stop(name, interrupting: [])
            if outcome.ok {
                stopped.append(name)
                notes.removeAll { $0.space == name }
                notes.append(Note(space: name, hours: limit, date: time))
            }
        }
        return stopped
    }
}
