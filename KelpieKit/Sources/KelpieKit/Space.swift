import Foundation

public enum SpaceState: String, Codable, Sendable, Equatable {
    /// No agent runs in the space.
    case off
    /// Every agent is idle: its status is `idle` or `done`.
    case idle
    /// At least one agent is not idle (any status word other than `idle` and `done`, or none).
    case busy
    /// At least one agent cannot go on without a person: its status is `blocked`
    /// or `error`. Wins over `busy`.
    case blocked

    /// States in which a toggle interrupts something and therefore needs `force`.
    public var needsForce: Bool { self == .busy || self == .blocked }
}

public struct SpaceTab: Sendable, Equatable {
    public var number: Int
    public var terminal: HcTerminal

    public init(number: Int, terminal: HcTerminal) {
        self.number = number
        self.terminal = terminal
    }
}

/// A Herdr space: all terminals whose `where` names it, ordered by tab number.
public struct Space: Sendable, Equatable {
    public var name: String
    public var tabs: [SpaceTab]

    public init(name: String, tabs: [SpaceTab]) {
        self.name = name
        self.tabs = tabs.sorted { $0.number < $1.number }
    }

    public var agents: [HcTerminal] { tabs.map(\.terminal).filter(\.isAgent) }

    /// The shells without an agent, lowest tab number first. Whether one of them
    /// runs a plain program is not visible in `hc ls`.
    public var freeShells: [HcTerminal] { tabs.map(\.terminal).filter { !$0.isAgent } }

    /// The free shell with the lowest tab number.
    public var firstFreeShell: HcTerminal? { freeShells.first }

    /// Working directory of the tab with the lowest number.
    public var cwd: String? { tabs.first?.terminal.cwd }

    public var state: SpaceState { Self.state(ofAgents: agents) }

    public static func state(ofAgents agents: [HcTerminal]) -> SpaceState {
        if agents.isEmpty { return .off }
        if agents.contains(where: \.needsPerson) { return .blocked }
        return agents.allSatisfy(\.isIdle) ? .idle : .busy
    }

    /// When the space entered its state, as far as the agents' own times tell: for
    /// `blocked` the first agent that needs a person, for `busy` the first that is not
    /// idle, for `idle` the last that came to rest. Nil for `off`, and when one of
    /// those agents has no time.
    public var since: Int? {
        let relevant: [HcTerminal]
        switch state {
        case .off: return nil
        case .blocked: relevant = agents.filter(\.needsPerson)
        case .busy: relevant = agents.filter { !$0.isIdle }
        case .idle: relevant = agents
        }
        let times = relevant.compactMap(\.statusSince)
        guard times.count == relevant.count else { return nil }
        return state == .idle ? times.max() : times.min()
    }

    /// Groups live terminals by the space in `where` (never by `cwd`) and sorts the
    /// spaces alphabetically, case-insensitive. Terminals without a parsable `where`
    /// belong to no space and are left out.
    public static func spaces(from terminals: [HcTerminal]) -> [Space] {
        var tabsBySpace: [String: [SpaceTab]] = [:]
        for terminal in terminals {
            if let state = terminal.state, state != "live" { continue }
            guard let location = terminal.where, let parts = HcListParser.splitWhere(location) else { continue }
            tabsBySpace[parts.space, default: []].append(SpaceTab(number: parts.tab, terminal: terminal))
        }
        return tabsBySpace
            .map { Space(name: $0.key, tabs: $0.value) }
            .sorted {
                let order = $0.name.caseInsensitiveCompare($1.name)
                return order == .orderedSame ? $0.name < $1.name : order == .orderedAscending
            }
    }

    /// The wire representation for the `status` message.
    public var status: SpaceStatus {
        SpaceStatus(
            space: name,
            state: state,
            terminals: tabs.count,
            agents: tabs.filter(\.terminal.isAgent).map {
                AgentStatus(
                    address: $0.terminal.address, agent: $0.terminal.agent, status: $0.terminal.status,
                    msg: $0.terminal.msg, kind: $0.terminal.kind, progress: $0.terminal.progress,
                    tab: $0.number
                )
            },
            since: since
        )
    }
}
