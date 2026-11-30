import Foundation

public enum DeckProtocol {
    /// 2 added the state `blocked` and the agents' `msg`, `kind` and `progress`.
    public static let version = 2
    public static let port: UInt16 = 27042
    /// Longest accepted line, without the newline.
    public static let maxLineBytes = 64 * 1024
    /// The Mac sends `status` at least this often.
    public static let heartbeatInterval: Duration = .seconds(2)
    /// The iPad counts as disconnected after this long without `status`.
    public static let statusTimeout: Duration = .seconds(6)
    /// What the Mac may say it can do, in `can` of its `hello`: interrupt a working
    /// agent without stopping it.
    public static let canInterrupt = "interrupt"
    /// Also in `can`: stop several idle spaces with one message.
    public static let canStopIdle = "stop_idle"
    /// Also in `can`: stop a space and start it again with one message.
    public static let canRestart = "restart"
    /// How long a button waits for a restart, which is a stop, a wait and a start.
    public static let restartTimeout: Duration = .seconds(90)
    /// What the device with the buttons may say it is, in `device` of its `hello`.
    public static let devicePad = "pad"
    public static let devicePhone = "phone"
    /// How long a button waits for its toggle to show an effect.
    public static let toggleTimeout: Duration = .seconds(30)
}

public struct AgentStatus: Codable, Sendable, Equatable {
    public var address: String
    public var agent: String
    public var status: String?
    /// The agent's own short text about what it is doing.
    public var msg: String?
    /// Why it is blocked: `permission`, `question` or `auth`.
    public var kind: String?
    /// 0 to 100.
    public var progress: Int?
    /// The number of the agent's tab in its space, as the Herdr app shows it. Nil from
    /// a Mac app before 0.6.0.
    public var tab: Int?

    public init(
        address: String, agent: String, status: String?,
        msg: String? = nil, kind: String? = nil, progress: Int? = nil, tab: Int? = nil
    ) {
        self.tab = tab
        self.address = address
        self.agent = agent
        self.status = status
        self.msg = msg
        self.kind = kind
        self.progress = progress
    }
}

extension AgentStatus {
    /// The state of this agent alone, by the rule that gives a space its state. Never
    /// `off`: an agent that is listed runs.
    public var state: SpaceState {
        if status.map(HcTerminal.needsPersonStatuses.contains) ?? false { return .blocked }
        return status.map(HcTerminal.restingStatuses.contains) ?? false ? .idle : .busy
    }

    public var hasError: Bool { status == HcTerminal.errorStatus }

    /// The agent's own short text, if it gave one.
    public var detail: String? {
        guard let text = msg?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// How far the agent says it is, 0 to 100. Nil when it does not say.
    public var shownProgress: Int? {
        progress.map { min(max($0, 0), 100) }
    }
}

public struct SpaceStatus: Codable, Sendable, Equatable, Identifiable {
    public var space: String
    public var state: SpaceState
    public var terminals: Int
    public var agents: [AgentStatus]
    /// When the space entered its state, in seconds since 1970 by the Mac's clock.
    /// Nil when the Mac did not see the change, as for everything in its first list.
    public var since: Int?
    /// The name of an SF Symbol for the space's button, from the Mac's configuration.
    public var icon: String?
    /// The names of the space's actions, from the Mac's configuration. The commands
    /// behind them stay on the Mac.
    public var actions: [String]?
    /// Those of `actions` that are typed into a shell tab of the space. For them the
    /// Mac reports that they were typed, not how they ended.
    public var typed: [String]?
    /// The name of the action that runs for the space right now.
    public var running: String?
    /// The names of the agents the space can be started with instead of its usual one,
    /// from the Mac's configuration. The commands behind them stay on the Mac.
    public var starters: [String]?

    public var id: String { space }

    /// The agent the space's state comes from: one that needs a person first (blocked
    /// or error), else the first that is not idle. Nil when all are idle or there is none.
    public var leadingAgent: AgentStatus? {
        agents.first { $0.status.map(HcTerminal.needsPersonStatuses.contains) ?? false }
            ?? agents.first { !($0.status.map(HcTerminal.restingStatuses.contains) ?? false) }
    }

    /// The names of the spaces "stop all" would stop: those whose agents are all idle.
    public static func idleNames(in spaces: [SpaceStatus]) -> [String] {
        spaces.filter { $0.state == .idle }.map(\.space)
    }

    /// What the Mac menu and the iPad show: without the hidden spaces and, if wanted,
    /// with the active ones first (needs you, working, ready, then off). Pinned spaces
    /// come before all others and are not moved by their state. Within the pinned ones,
    /// and within a group of the others, a space with a lower `order` comes first; those
    /// without one follow in the given order, which is alphabetical. `icon` gives each
    /// space the symbol from the configuration.
    public static func arranged(
        _ spaces: [SpaceStatus], hidden: (String) -> Bool = { _ in false }, activeFirst: Bool,
        icon: (String) -> String? = { _ in nil },
        actions: (String) -> [String] = { _ in [] },
        typed: (String) -> [String] = { _ in [] },
        pinned: (String) -> Bool = { _ in false },
        order: (String) -> Int? = { _ in nil },
        starters: (String) -> [String] = { _ in [] }
    ) -> [SpaceStatus] {
        let visible = spaces.filter { !hidden($0.space) }.map { space in
            var space = space
            space.icon = icon(space.space)
            let names = actions(space.space)
            space.actions = names.isEmpty ? nil : names
            let inTab = typed(space.space).filter(names.contains)
            space.typed = inTab.isEmpty ? nil : inTab
            let agents = starters(space.space)
            space.starters = agents.isEmpty ? nil : agents
            return space
        }
        func rank(_ state: SpaceState) -> Int {
            switch state {
            case .blocked: 0
            case .busy: 1
            case .idle: 2
            case .off: 3
            }
        }
        // Pinned or not, then the state where it counts, then the own order, then the name.
        let keyed = visible.enumerated().map { offset, space -> (key: (Int, Int, Int, Int), space: SpaceStatus) in
            let isPinned = pinned(space.space)
            return ((
                isPinned ? 0 : 1,
                activeFirst && !isPinned ? rank(space.state) : 0,
                order(space.space) ?? Int.max,
                offset
            ), space)
        }
        return keyed.sorted { $0.key < $1.key }.map(\.space)
    }

    /// What a list as a whole asks for, for the Mac's menu bar icon: `blocked` when a
    /// space needs a person, else `busy` when one works, else nil.
    public static func attention(in spaces: [SpaceStatus]) -> SpaceState? {
        if spaces.contains(where: { $0.state == .blocked }) { return .blocked }
        return spaces.contains { $0.state == .busy } ? .busy : nil
    }

    /// True when the space is `blocked` because of an agent's error, not a question.
    public var hasError: Bool {
        state == .blocked && leadingAgent?.status == HcTerminal.errorStatus
    }

    /// The short text to show under the space's name, if the leading agent gave one.
    public var detail: String? {
        leadingAgent?.detail
    }

    /// How far the leading agent says it is, 0 to 100. Nil when it does not say.
    public var progress: Int? {
        leadingAgent?.shownProgress
    }

    public init(
        space: String, state: SpaceState, terminals: Int, agents: [AgentStatus], since: Int? = nil,
        icon: String? = nil, actions: [String]? = nil, typed: [String]? = nil,
        running: String? = nil, starters: [String]? = nil
    ) {
        self.starters = starters
        self.typed = typed
        self.actions = actions
        self.running = running
        self.icon = icon
        self.space = space
        self.state = state
        self.terminals = terminals
        self.agents = agents
        self.since = since
    }
}

/// The messages of SPEC.md section 4.
public enum DeckMessage: Sendable, Equatable {
    // Mac → iPad
    /// `language` is set by the Mac only: the language the iPad should show.
    /// `can` too: what it understands beyond the plain protocol (see `DeckProtocol`).
    case hello(version: Int, host: String, language: Language? = nil, can: [String] = [], device: String? = nil)
    /// `now` is the Mac's clock when it sent the message, in seconds since 1970. The
    /// iPad measures every `since` against it, so its own clock does not matter.
    case status(spaces: [SpaceStatus], now: Int? = nil)
    /// `message` is English. `problem` says the same for a failure Kelpie has words
    /// for in both languages.
    case result(id: String, ok: Bool, message: String, problem: SpaceProblem? = nil)
    // iPad → Mac
    case toggle(id: String, space: String, force: Bool)
    /// Interrupt the working agents of the space; they stay. Sent only to a Mac whose
    /// `hello` said it can.
    case interrupt(id: String, space: String)
    /// Stop these spaces, each only if it is idle by then. Sent only to a Mac whose
    /// `hello` said it can.
    case stopIdle(id: String, spaces: [String])
    /// Stop the space and start it again. `force` as for `toggle`. Sent only to a Mac
    /// whose `hello` said it can.
    case restart(id: String, space: String, force: Bool)
    /// Run the action of that name for the space. Only a name the Mac listed in the
    /// space's `actions` is sent; the Mac looks the command up in its configuration.
    case action(id: String, space: String, name: String)
    /// Start a space that is off with the agent of that name instead of its usual one.
    /// Only a name the Mac listed in the space's `starters` is sent.
    case start(id: String, space: String, name: String)
}

public enum DeckCodecError: Error, Equatable, Sendable {
    /// Not a JSON object, or a known `type` with missing or mistyped fields.
    case invalidJSON(String)
    /// A line longer than `DeckProtocol.maxLineBytes`.
    case oversized
}

public enum DeckCodec {
    private struct Envelope: Decodable {
        var type: String
    }

    private struct Hello: Codable {
        var type = "hello"
        var v: Int
        var host: String
        /// Optional, and a plain string so an unknown language is ignored, not an error.
        var lang: String?
        /// Optional: an older app sends none and ignores it.
        var can: [String]?
        /// Optional, from the device with the buttons: `pad` or `phone`.
        var device: String?
    }

    private struct Status: Codable {
        var type = "status"
        var spaces: [SpaceStatus]
        var now: Int?
    }

    private struct Result: Codable {
        var type = "result"
        var id: String
        var ok: Bool
        var message: String
        var problem: SpaceProblem?
    }

    private struct Toggle: Codable {
        var type = "toggle"
        var id: String
        var space: String
        var force: Bool?
    }

    private struct Restart: Codable {
        var type = "restart"
        var id: String
        var space: String
        var force: Bool?
    }

    private struct Action: Codable {
        var type = "action"
        var id: String
        var space: String
        var name: String
    }

    private struct Start: Codable {
        var type = "start"
        var id: String
        var space: String
        var name: String
    }

    private struct StopIdle: Codable {
        var type = "stop_idle"
        var id: String
        var spaces: [String]
    }

    private struct Interrupt: Codable {
        var type = "interrupt"
        var id: String
        var space: String
    }

    /// One line including the trailing newline.
    public static func encode(_ message: DeckMessage) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let body: Data
        do {
            switch message {
            case let .hello(version, host, language, can, device):
                body = try encoder.encode(Hello(
                    v: version, host: host, lang: language?.rawValue, can: can.isEmpty ? nil : can,
                    device: device
                ))
            case let .status(spaces, now):
                body = try encoder.encode(Status(spaces: spaces, now: now))
            case let .result(id, ok, text, problem):
                body = try encoder.encode(Result(id: id, ok: ok, message: text, problem: problem))
            case let .toggle(id, space, force):
                body = try encoder.encode(Toggle(id: id, space: space, force: force))
            case let .interrupt(id, space):
                body = try encoder.encode(Interrupt(id: id, space: space))
            case let .stopIdle(id, spaces):
                body = try encoder.encode(StopIdle(id: id, spaces: spaces))
            case let .restart(id, space, force):
                body = try encoder.encode(Restart(id: id, space: space, force: force))
            case let .action(id, space, name):
                body = try encoder.encode(Action(id: id, space: space, name: name))
            case let .start(id, space, name):
                body = try encoder.encode(Start(id: id, space: space, name: name))
            }
        } catch {
            // Only strings, integers and booleans are encoded; this cannot fail.
            preconditionFailure("DeckMessage is not encodable: \(error)")
        }
        return body + Data([0x0A])
    }

    /// Decodes one line. Returns nil for an unknown `type`, which the protocol ignores.
    public static func decode(_ line: Data) throws -> DeckMessage? {
        let decoder = JSONDecoder()
        do {
            switch try decoder.decode(Envelope.self, from: line).type {
            case "hello":
                let hello = try decoder.decode(Hello.self, from: line)
                return .hello(
                    version: hello.v, host: hello.host,
                    language: hello.lang.flatMap(Language.init(rawValue:)), can: hello.can ?? [],
                    device: hello.device
                )
            case "status":
                let status = try decoder.decode(Status.self, from: line)
                return .status(spaces: status.spaces, now: status.now)
            case "result":
                let result = try decoder.decode(Result.self, from: line)
                return .result(
                    id: result.id, ok: result.ok, message: result.message, problem: result.problem
                )
            case "toggle":
                let toggle = try decoder.decode(Toggle.self, from: line)
                return .toggle(id: toggle.id, space: toggle.space, force: toggle.force ?? false)
            case "interrupt":
                let interrupt = try decoder.decode(Interrupt.self, from: line)
                return .interrupt(id: interrupt.id, space: interrupt.space)
            case "stop_idle":
                let stop = try decoder.decode(StopIdle.self, from: line)
                return .stopIdle(id: stop.id, spaces: stop.spaces)
            case "restart":
                let restart = try decoder.decode(Restart.self, from: line)
                return .restart(id: restart.id, space: restart.space, force: restart.force ?? false)
            case "action":
                let action = try decoder.decode(Action.self, from: line)
                return .action(id: action.id, space: action.space, name: action.name)
            case "start":
                let start = try decoder.decode(Start.self, from: line)
                return .start(id: start.id, space: start.space, name: start.name)
            default:
                return nil
            }
        } catch {
            throw DeckCodecError.invalidJSON(String(describing: error))
        }
    }
}

/// Cuts a byte stream into lines. Feed it whatever the socket delivers.
public struct LineFramer: Sendable {
    private var buffer = Data()
    private let maxLineBytes: Int

    public init(maxLineBytes: Int = DeckProtocol.maxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    /// Returns the complete lines (without newline, empty lines dropped) and keeps the rest.
    /// Throws `DeckCodecError.oversized` as soon as a line exceeds the limit.
    public mutating func append(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            guard line.count <= maxLineBytes else { throw DeckCodecError.oversized }
            if !line.isEmpty { lines.append(Data(line)) }
            buffer = Data(buffer[buffer.index(after: newline)...])
        }
        guard buffer.count <= maxLineBytes else { throw DeckCodecError.oversized }
        return lines
    }

    /// Lines decoded into messages; unknown types are dropped.
    public mutating func messages(from data: Data) throws -> [DeckMessage] {
        try append(data).compactMap { try DeckCodec.decode($0) }
    }
}
