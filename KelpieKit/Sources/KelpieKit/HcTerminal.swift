import Foundation

/// One entry of `hc ls --json`. This is the shape the `hc` command line prints,
/// not the API type `Terminal` (see docs/findings.md, point 1).
public struct HcTerminal: Codable, Sendable, Equatable {
    /// `agent` value of a free shell.
    public static let shellAgent = "zsh"
    public static let idleStatus = "idle"
    public static let doneStatus = "done"
    /// Status words of an agent that waits at its prompt: `done` is what Claude Code
    /// reports after it finished a turn (see docs/findings.md).
    public static let restingStatuses: Set<String> = [idleStatus, doneStatus]
    public static let blockedStatus = "blocked"
    public static let errorStatus = "error"
    /// Status words that mean the agent cannot go on without a person.
    public static let needsPersonStatuses: Set<String> = [blockedStatus, errorStatus]

    public var address: String
    public var agent: String
    public var cwd: String?
    public var state: String?
    /// Only present for agents: `idle`, `working`, `done`, `blocked`, `error`, or any other word.
    public var status: String?
    public var turn: Int?
    /// `"<space name> / <tab number>"`. Missing for terminals outside a Herdr space.
    public var `where`: String?

    // Not part of `hc ls`: filled in from `hc get` for agents (see `SpaceController`).
    /// The agent's own short text about what it is doing.
    public var msg: String?
    /// Why it is blocked: `permission`, `question` or `auth`.
    public var kind: String?
    /// 0 to 100, when the agent says.
    public var progress: Int?
    /// When the status word last changed, in seconds since 1970 (`status_ms` of `hc get`).
    public var statusSince: Int?

    public init(
        address: String, agent: String, cwd: String? = nil, state: String? = "live",
        status: String? = nil, turn: Int? = nil, where: String? = nil
    ) {
        self.address = address
        self.agent = agent
        self.cwd = cwd
        self.state = state
        self.status = status
        self.turn = turn
        self.where = `where`
    }

    public var isAgent: Bool { agent != Self.shellAgent }
    /// The agent waits at its prompt and nothing is running: `idle` or `done`.
    public var isIdle: Bool { status.map(Self.restingStatuses.contains) ?? false }
    /// The agent cannot go on without a person: it waits for a permission, a question
    /// or a login, or it reports an error.
    public var needsPerson: Bool { status.map(Self.needsPersonStatuses.contains) ?? false }
}

public enum HcListError: Error, Equatable, Sendable {
    /// The output of `hc ls --json` could not be decoded.
    case invalidOutput(String)
}

public enum HcListParser {
    private struct ListResult: Decodable {
        var terminals: [HcTerminal]
    }

    /// Decodes the output of `hc ls --json`. Unknown fields are ignored.
    public static func terminals(from data: Data) throws -> [HcTerminal] {
        do {
            return try JSONDecoder().decode(ListResult.self, from: data).terminals
        } catch {
            throw HcListError.invalidOutput(String(describing: error))
        }
    }

    /// Splits `"<space name> / <tab number>"`, equivalent to `^(.*) / (\d+)$`.
    public static func splitWhere(_ value: String) -> (space: String, tab: Int)? {
        guard let separator = value.range(of: " / ", options: .backwards) else { return nil }
        let digits = value[separator.upperBound...]
        guard !digits.isEmpty, digits.utf8.allSatisfy({ (0x30...0x39).contains($0) }),
              let tab = Int(digits)
        else { return nil }
        return (String(value[..<separator.lowerBound]), tab)
    }
}
