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
    func listTerminals() async throws -> [HcTerminal]
    /// Pastes text and presses enter. Never forces a blocked program.
    func send(_ terminal: String, text: String) async throws
    func interrupt(_ terminal: String) async throws -> HcInterruptResult
    func wait(_ terminal: String) async throws -> HcWaitResult
}
