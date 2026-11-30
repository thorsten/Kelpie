import Foundation

public enum SpaceHook: String, Sendable, Equatable {
    case up
    case down
}

public enum SpacesConfigError: Error, Equatable, Sendable, LocalizedError {
    case invalidFile(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidFile(reason): "spaces.json is not valid: \(reason)"
        }
    }
}

/// A named command of a space beyond starting and stopping its agent ("Run tests").
/// The iPad only ever sees and sends the name.
public struct SpaceAction: Codable, Sendable, Equatable {
    public static let maxNameLength = 40
    /// More than this many per space are not offered.
    public static let maxCount = 12

    public var name: String
    /// A shell command. Run like a hook, out of sight, unless `tab` says otherwise.
    public var run: String
    /// True types the command into a free shell tab of the space instead, where it is
    /// seen running. Kelpie then does not learn how it ends.
    public var tab: Bool?

    public init(name: String, run: String, tab: Bool? = nil) {
        self.name = name
        self.run = run
        self.tab = tab
    }

    public var isTyped: Bool { tab == true }
}

/// An agent command with a name, offered next to the one a tap starts ("Codex").
/// The iPad only ever sees and sends the name.
public struct NamedAgent: Codable, Sendable, Equatable {
    public static let maxNameLength = 40
    /// More than this many per space are not offered.
    public static let maxCount = 8

    public var name: String
    /// The command typed into the shell to start the agent.
    public var run: String

    public init(name: String, run: String) {
        self.name = name
        self.run = run
    }
}

/// `~/.config/kelpie/spaces.json` (SPEC.md 5.4). A space's own entry wins over
/// `defaults`; without either, the fallback agent command applies and there are no hooks.
public struct SpacesConfig: Sendable, Equatable {
    public static let builtInAgent = "sandbox run claude"
    public static let noAgent = "none"
    public static let defaultsKey = "defaults"

    public struct Entry: Codable, Sendable, Equatable {
        public var agent: String?
        public var up: String?
        public var down: String?
        /// True keeps the space out of the Mac menu and off the iPad.
        public var hidden: Bool?
        /// Whether the Mac notifies when this space's agent finishes. Unset means: as
        /// `defaults` says, and without that as the switch in the settings.
        public var notifyFinished: Bool?
        /// The name of an SF Symbol shown on the space's button on the iPad.
        public var icon: String?
        /// Named commands offered next to the space's button, in this order.
        public var actions: [SpaceAction]?
        /// True keeps the space at the front of the list, whatever its state.
        public var pinned: Bool?
        /// The space's place among the others: lower numbers first, spaces without a
        /// number after them by name.
        public var order: Int?
        /// A key press that toggles the space from any app on the Mac.
        public var shortcut: KeyShortcut?
        /// Further agent commands by name, to start the space with instead of `agent`.
        public var agents: [NamedAgent]?
        /// After this many hours of being idle the space's agents are stopped. 0 means
        /// never, also against `defaults`; unset means what `defaults` says.
        public var stopIdleAfterHours: Int?

        public init(
            agent: String? = nil, up: String? = nil, down: String? = nil, hidden: Bool? = nil,
            notifyFinished: Bool? = nil, icon: String? = nil, actions: [SpaceAction]? = nil,
            pinned: Bool? = nil, order: Int? = nil, shortcut: KeyShortcut? = nil,
            agents: [NamedAgent]? = nil, stopIdleAfterHours: Int? = nil
        ) {
            self.stopIdleAfterHours = stopIdleAfterHours
            self.agents = agents
            self.shortcut = shortcut
            self.pinned = pinned
            self.order = order
            self.actions = actions
            self.icon = icon
            self.agent = agent
            self.up = up
            self.down = down
            self.hidden = hidden
            self.notifyFinished = notifyFinished
        }

        /// The same entry with surrounding whitespace removed and empty values unset.
        public var normalized: Entry {
            func clean(_ value: String?) -> String? {
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? nil : trimmed
            }
            // An action needs a name and a command; of two with one name the first stays.
            var names: Set<String> = []
            let kept = (actions ?? []).compactMap { action -> SpaceAction? in
                guard let run = clean(action.run),
                      let name = clean(action.name).map({ String($0.prefix(SpaceAction.maxNameLength)) }),
                      names.insert(name).inserted
                else { return nil }
                return SpaceAction(name: name, run: run, tab: action.isTyped ? true : nil)
            }
            // The same for a named agent.
            var agentNames: Set<String> = []
            let keptAgents = (agents ?? []).compactMap { agent -> NamedAgent? in
                guard let run = clean(agent.run),
                      let name = clean(agent.name).map({ String($0.prefix(NamedAgent.maxNameLength)) }),
                      agentNames.insert(name).inserted
                else { return nil }
                return NamedAgent(name: name, run: run)
            }
            return Entry(
                agent: clean(agent), up: clean(up), down: clean(down),
                hidden: hidden == true ? true : nil, notifyFinished: notifyFinished,
                icon: clean(icon), actions: kept.isEmpty ? nil : kept,
                pinned: pinned == true ? true : nil, order: order,
                // One without ⌃, ⌥ or ⌘ would take a key away from typing.
                shortcut: shortcut?.isUsable == true ? shortcut : nil,
                agents: keptAgents.isEmpty ? nil : keptAgents,
                stopIdleAfterHours: stopIdleAfterHours.map { max($0, 0) }
            )
        }

        public var isEmpty: Bool {
            agent == nil && up == nil && down == nil && hidden == nil && notifyFinished == nil
                && icon == nil && actions == nil && pinned == nil && order == nil && shortcut == nil && agents == nil
                && stopIdleAfterHours == nil
        }
    }

    public var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public init(data: Data) throws {
        do {
            entries = try JSONDecoder().decode([String: Entry].self, from: data)
        } catch {
            throw SpacesConfigError.invalidFile(String(describing: error))
        }
    }

    #if os(macOS)
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".config/kelpie/spaces.json", directoryHint: .notDirectory)
    }
    #endif

    /// A missing file is the empty configuration; an unreadable or invalid one is an error.
    public static func load(from url: URL) throws -> SpacesConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return SpacesConfig() }
        do {
            return try SpacesConfig(data: Data(contentsOf: url))
        } catch let error as SpacesConfigError {
            throw error
        } catch {
            throw SpacesConfigError.invalidFile(String(describing: error))
        }
    }

    private func value(_ key: KeyPath<Entry, String?>, for space: String) -> String? {
        let candidates = space == Self.defaultsKey ? [entries[space]] : [entries[space], entries[Self.defaultsKey]]
        for case let entry? in candidates {
            if let value = entry[keyPath: key] {
                // An entry that sets the key decides, even when it sets it to "".
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    /// Where a space's agent command comes from.
    public enum Source: Sendable, Equatable {
        /// The space's own entry.
        case space
        /// The entry `defaults`.
        case defaults
        /// Neither: the command from the app's settings, or the built-in one.
        case fallback
    }

    public func agentSource(for space: String) -> Source {
        if entries[space]?.agent != nil { return .space }
        if space != Self.defaultsKey, entries[Self.defaultsKey]?.agent != nil { return .defaults }
        return .fallback
    }

    /// Whether the space is kept out of the menu and off the iPad. Only a space's own
    /// entry counts; `defaults` cannot hide everything.
    public func isHidden(_ space: String) -> Bool {
        space != Self.defaultsKey && entries[space]?.hidden == true
    }

    /// Whether the space stays at the front of the list. Only a space's own entry
    /// counts, as for `hidden`.
    public func isPinned(_ space: String) -> Bool {
        space != Self.defaultsKey && entries[space]?.pinned == true
    }

    /// The space's place among the others, from its own entry. Nil without one.
    public func order(for space: String) -> Int? {
        space == Self.defaultsKey ? nil : entries[space]?.order
    }

    /// The key press that toggles a space, from its own entry. Nil without one, and for
    /// one without ⌃, ⌥ or ⌘.
    public func shortcut(for space: String) -> KeyShortcut? {
        space == Self.defaultsKey ? nil : entries[space]?.normalized.shortcut
    }

    /// Every space with a shortcut, by name.
    public var shortcuts: [String: KeyShortcut] {
        var result: [String: KeyShortcut] = [:]
        for name in configuredSpaces {
            result[name] = shortcut(for: name)
        }
        return result
    }

    /// The first other space, by name, that the same key press already belongs to.
    public func space(using shortcut: KeyShortcut, except space: String) -> String? {
        configuredSpaces.first { name in
            name != space && self.shortcut(for: name)?.isSameKeys(as: shortcut) == true
        }
    }

    /// Whether a text has the form of an SF Symbol's name: lower-case letters, digits
    /// and dots, at most 64 characters. Whether such a symbol exists is for the device
    /// to say that draws it.
    public static func isSymbolName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 64 && name.utf8.allSatisfy {
            (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2E
        }
    }

    /// The symbol for a space's button, from the space's own entry. Nil without one,
    /// and for a text that cannot be a symbol's name.
    public func icon(for space: String) -> String? {
        guard space != Self.defaultsKey, let name = entries[space]?.normalized.icon,
              Self.isSymbolName(name)
        else { return nil }
        return name
    }

    /// The actions of a space: those of `defaults`, which every space has, then its
    /// own. An own action replaces the default one of the same name, in its place.
    public func actions(for space: String) -> [SpaceAction] {
        var result = entries[Self.defaultsKey]?.normalized.actions ?? []
        if space != Self.defaultsKey {
            for action in entries[space]?.normalized.actions ?? [] {
                if let index = result.firstIndex(where: { $0.name == action.name }) {
                    result[index] = action
                } else {
                    result.append(action)
                }
            }
        }
        return Array(result.prefix(SpaceAction.maxCount))
    }

    /// After how many hours of being idle a space's agents are stopped: the space's own
    /// entry decides, then `defaults`. Nil for never, which is also what 0 says.
    public func stopIdleAfterHours(for space: String) -> Int? {
        let own = entries[space]?.stopIdleAfterHours
        let general = space == Self.defaultsKey ? nil : entries[Self.defaultsKey]?.stopIdleAfterHours
        guard let hours = own ?? general, hours > 0 else { return nil }
        return hours
    }

    /// The named agents of a space: those of `defaults`, which every space has, then
    /// its own. An own one replaces the default one of the same name, in its place.
    public func namedAgents(for space: String) -> [NamedAgent] {
        var result = entries[Self.defaultsKey]?.normalized.agents ?? []
        if space != Self.defaultsKey {
            for agent in entries[space]?.normalized.agents ?? [] {
                if let index = result.firstIndex(where: { $0.name == agent.name }) {
                    result[index] = agent
                } else {
                    result.append(agent)
                }
            }
        }
        return Array(result.prefix(NamedAgent.maxCount))
    }

    /// Whether a notification is wanted when this space's agent finishes: the space's
    /// own entry decides, then `defaults`, then the switch in the settings.
    public func notifiesWhenFinished(_ space: String, fallback: Bool) -> Bool {
        if let own = entries[space]?.notifyFinished { return own }
        if space != Self.defaultsKey, let general = entries[Self.defaultsKey]?.notifyFinished { return general }
        return fallback
    }

    /// True if any entry asks for a finished notification, whatever the settings say.
    public var anyEntryNotifiesWhenFinished: Bool {
        entries.values.contains { $0.notifyFinished == true }
    }

    /// The names with an entry of their own, without `defaults`.
    public var configuredSpaces: [String] {
        entries.keys.filter { $0 != Self.defaultsKey }.sorted {
            $0.caseInsensitiveCompare($1) == .orderedAscending
        }
    }

    /// The command that starts the agent, or nil when the space is configured with `none`.
    public func agentCommand(for space: String, fallback: String = SpacesConfig.builtInAgent) -> String? {
        let command = value(\.agent, for: space) ?? fallback
        return command == Self.noAgent ? nil : command
    }

    public func hook(_ hook: SpaceHook, for space: String) -> String? {
        switch hook {
        case .up: value(\.up, for: space)
        case .down: value(\.down, for: space)
        }
    }
}
