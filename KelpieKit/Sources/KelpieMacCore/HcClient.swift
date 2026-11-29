import Foundation
import KelpieKit

/// Result of `hc interrupt`.
public struct HcInterruptResult: Codable, Sendable, Equatable {
    /// `esc` for programs that report status, else `ctrl+c`.
    public var key: String
    /// `stopped`, `exited`, `still_working` or `unknown`.
    public var outcome: String

    public init(key: String, outcome: String) {
        self.key = key
        self.outcome = outcome
    }
}

/// Result of `hc wait`. A timeout is not an error but `ended == false`.
public struct HcWaitResult: Codable, Sendable, Equatable {
    public var ended: Bool
    public var reason: String
    public var status: String?

    public init(ended: Bool, reason: String, status: String? = nil) {
        self.ended = ended
        self.reason = reason
        self.status = status
    }
}

/// The part of `hc get --json` that tells whether a shell sits at its prompt.
/// `hc ls` cannot tell: it lists a shell that runs `sleep 60` as `zsh` all the same.
public struct HcTerminalDetail: Codable, Sendable, Equatable {
    public struct Foreground: Codable, Sendable, Equatable {
        public var pid: Int
        public var name: String

        public init(pid: Int, name: String) {
            self.pid = pid
            self.name = name
        }
    }

    /// The agent's status record. `hc ls` prints only its `state`.
    public struct Status: Codable, Sendable, Equatable {
        public var state: String
        public var msg: String?
        public var kind: String?
        public var progress: Int?

        public init(state: String, msg: String? = nil, kind: String? = nil, progress: Int? = nil) {
            self.state = state
            self.msg = msg
            self.kind = kind
            self.progress = progress
        }
    }

    public var address: String
    /// The program the terminal was started with, for a tab the login shell.
    public var pid: Int?
    /// What runs in the foreground right now.
    public var foreground: Foreground?
    public var status: Status?
    /// When the status word last changed, in ms since 1970; nil if the program never
    /// reported a status.
    public var statusMs: Int?

    enum CodingKeys: String, CodingKey {
        case address, pid, foreground, status
        case statusMs = "status_ms"
    }

    public init(
        address: String, pid: Int?, foreground: Foreground?, status: Status? = nil,
        statusMs: Int? = nil
    ) {
        self.address = address
        self.pid = pid
        self.foreground = foreground
        self.status = status
        self.statusMs = statusMs
    }

    /// True when the terminal's own program is the foreground process, which for a
    /// shell tab means it waits at the prompt. Unknown counts as not at the prompt.
    public var isAtPrompt: Bool {
        guard let pid, let foreground else { return false }
        return foreground.pid == pid
    }
}

public enum HcError: Error, Equatable, Sendable, LocalizedError {
    /// The `hc` binary could not be started.
    case notRunnable(path: String, reason: String)
    /// `hc` exited with an error. `kind` is hc's own word (`not_found`, `blocked`, …).
    case failed(command: String, exitCode: Int32, kind: String?, message: String)
    /// `hc` did not come back in time and was ended (the `hc` process, not a terminal).
    case timedOut(command: String, seconds: Int)
    /// `hc` succeeded but printed something unexpected.
    case unexpectedOutput(command: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .notRunnable(path, reason):
            "hc cannot be run at \(path): \(reason)"
        case let .failed(command, exitCode, kind, message):
            "hc \(command) failed (\(kind ?? "exit \(exitCode)")): \(message)"
        case let .timedOut(command, seconds):
            "hc \(command) did not answer within \(seconds) s"
        case let .unexpectedOutput(command, reason):
            "hc \(command) printed unexpected output: \(reason)"
        }
    }
}

/// The part of `hc` that Kelpie uses. There is deliberately no `kill` and no `rm`
/// (SPEC.md 5.3): ending the login shell would close the tab in the space.
public protocol HcClient: Sendable {
    /// The version `hc --version` reports, as in "0.1.22".
    func version() async throws -> String
    func listTerminals() async throws -> [HcTerminal]
    func get(_ terminal: String) async throws -> HcTerminalDetail
    /// Pastes text and presses enter. Never forces a blocked program.
    func send(_ terminal: String, text: String) async throws
    func interrupt(_ terminal: String) async throws -> HcInterruptResult
    func wait(_ terminal: String) async throws -> HcWaitResult
}
