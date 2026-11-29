import Foundation

/// A change of a space's state that is worth telling the user about.
public struct SpaceEvent: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The space became `blocked`: an agent waits for a person or reports an error.
        case needsYou
        /// The space went from `busy` to `idle`: the agent finished its turn.
        case finished
    }

    public var kind: Kind
    /// The space in its new state.
    public var space: SpaceStatus

    public init(kind: Kind, space: SpaceStatus) {
        self.kind = kind
        self.space = space
    }

    /// Compares two consecutive lists. Only spaces present in both count, so the first
    /// list after a start or a reconnect reports nothing.
    public static func events(from old: [SpaceStatus], to new: [SpaceStatus]) -> [SpaceEvent] {
        let before = Dictionary(old.map { ($0.space, $0.state) }, uniquingKeysWith: { first, _ in first })
        return new.compactMap { space in
            guard let previous = before[space.space], previous != space.state else { return nil }
            switch (previous, space.state) {
            case (_, .blocked): return SpaceEvent(kind: .needsYou, space: space)
            case (.busy, .idle): return SpaceEvent(kind: .finished, space: space)
            default: return nil
            }
        }
    }

    /// Title and text for a notification.
    public func notice(_ language: Language) -> (title: String, text: String) {
        let name = space.space
        switch kind {
        case .needsYou:
            return (
                space.hasError
                    ? language.pick("\(name) meldet einen Fehler", "\(name) reports an error")
                    : language.pick("\(name) wartet auf dich", "\(name) is waiting for you"),
                // Without the agent's own text, an error has nothing to add to the title.
                space.detail ?? (space.hasError ? "" : space.hint(language) ?? "")
            )
        case .finished:
            return (
                language.pick("\(name) ist fertig", "\(name) is finished"),
                language.pick(
                    "Der Agent ist bereit für die nächste Aufgabe.",
                    "The agent is ready for the next task."
                )
            )
        }
    }
}
