import Foundation
import KelpieKit

/// An in-memory `hc` for tests. It records every call and can simulate what the real
/// one does to the terminal list: a sent agent command turns a shell into an idle agent,
/// `/exit` turns it back, `interrupt` plus `wait` end a turn.
public actor FakeHcClient: HcClient {
    public enum Call: Sendable, Equatable {
        case version
        case list
        case get(String)
        case send(String, String)
        case interrupt(String)
        case wait(String)
    }

    public private(set) var calls: [Call] = []
    public var terminals: [HcTerminal]
    /// Errors thrown by the next call of that kind for that terminal.
    public var sendErrors: [String: HcError] = [:]
    public var listError: HcError?
    /// Terminals whose `wait` reports `ended: false`.
    public var neverEnding: Set<String> = []
    /// Shells that run a foreground program, so they are not at the prompt.
    public var occupiedShells: Set<String> = []
    /// What `get` reports beyond `ls` for an agent: its text, block reason, progress.
    public var statusDetails: [String: HcTerminalDetail.Status] = [:]
    /// What `get` reports as `status_ms`, per terminal.
    public var statusTimes: [String: Int] = [:]
    /// What `version` reports; by default a version Kelpie was checked against.
    public var reportedVersion = "0.1.22"
    /// Name of the agent that a sent command starts.
    public var startedAgent = "claude-code"

    public init(terminals: [HcTerminal] = []) {
        self.terminals = terminals
    }

    public init(listOutput: Data) throws {
        terminals = try HcListParser.terminals(from: listOutput)
    }

    public func setTerminals(_ terminals: [HcTerminal]) { self.terminals = terminals }
    public func setSendError(_ error: HcError?, for terminal: String) { sendErrors[terminal] = error }
    public func setListError(_ error: HcError?) { listError = error }
    public func setOccupiedShells(_ terminals: Set<String>) { occupiedShells = terminals }
    public func setStatusDetail(_ detail: HcTerminalDetail.Status?, of terminal: String) {
        statusDetails[terminal] = detail
        if let detail { update(terminal) { $0.status = detail.state } }
    }

    public func setStatusTime(_ milliseconds: Int?, of terminal: String) { statusTimes[terminal] = milliseconds }
    public func setReportedVersion(_ version: String) { reportedVersion = version }
    public func setNeverEnding(_ terminals: Set<String>) { neverEnding = terminals }
    public func setStatus(_ status: String?, of terminal: String) { update(terminal) { $0.status = status } }

    /// Only the calls that change something: no `list`, no `get`.
    public var actions: [Call] {
        calls.filter {
            switch $0 {
            case .version, .list, .get: false
            case .send, .interrupt, .wait: true
            }
        }
    }

    private func update(_ address: String, _ change: (inout HcTerminal) -> Void) {
        guard let index = terminals.firstIndex(where: { $0.address == address }) else { return }
        change(&terminals[index])
    }

    private func require(_ address: String, command: String) throws {
        guard terminals.contains(where: { $0.address == address }) else {
            throw HcError.failed(command: command, exitCode: 3, kind: "not_found", message: "no terminal \"\(address)\"")
        }
    }

    public func version() async throws -> String {
        calls.append(.version)
        if let listError { throw listError }
        return reportedVersion
    }

    public func listTerminals() async throws -> [HcTerminal] {
        calls.append(.list)
        if let listError { throw listError }
        return terminals
    }

    public func get(_ terminal: String) async throws -> HcTerminalDetail {
        calls.append(.get(terminal))
        try require(terminal, command: "get")
        let occupied = occupiedShells.contains(terminal)
        let listed = terminals.first { $0.address == terminal }
        return HcTerminalDetail(
            address: terminal, pid: 100,
            foreground: .init(pid: occupied ? 200 : 100, name: occupied ? "sleep" : "zsh"),
            status: statusDetails[terminal] ?? listed?.status.map { .init(state: $0) },
            statusMs: statusTimes[terminal]
        )
    }

    public func send(_ terminal: String, text: String) async throws {
        calls.append(.send(terminal, text))
        try require(terminal, command: "send")
        if let error = sendErrors[terminal] { throw error }
        let agent = startedAgent
        update(terminal) { entry in
            if entry.isAgent {
                if text == "/exit" {
                    entry.agent = HcTerminal.shellAgent
                    entry.status = nil
                }
            } else {
                entry.agent = agent
                entry.status = HcTerminal.idleStatus
            }
        }
    }

    public func interrupt(_ terminal: String) async throws -> HcInterruptResult {
        calls.append(.interrupt(terminal))
        try require(terminal, command: "interrupt")
        if neverEnding.contains(terminal) {
            return HcInterruptResult(key: "esc", outcome: "still_working")
        }
        update(terminal) { $0.status = HcTerminal.idleStatus }
        return HcInterruptResult(key: "esc", outcome: "stopped")
    }

    public func wait(_ terminal: String) async throws -> HcWaitResult {
        calls.append(.wait(terminal))
        try require(terminal, command: "wait")
        let status = terminals.first { $0.address == terminal }?.status
        if neverEnding.contains(terminal) {
            return HcWaitResult(ended: false, reason: "timeout", status: status)
        }
        return HcWaitResult(ended: true, reason: "status", status: status)
    }
}

/// Records hooks instead of running them.
public actor FakeHookRunner: HookRunner {
    public struct Run: Sendable, Equatable {
        public var command: String
        public var cwd: String?
    }

    public private(set) var runs: [Run] = []
    public var failure: HookError?
    /// The time each run was given, in the order of `runs`.
    public private(set) var timeouts: [TimeInterval] = []
    /// How long each run takes.
    public var duration: Duration?

    public init() {}

    public func setFailure(_ failure: HookError?) { self.failure = failure }

    public func setDuration(_ duration: Duration?) { self.duration = duration }

    public func run(_ command: String, cwd: String?, timeout: TimeInterval) async throws {
        runs.append(Run(command: command, cwd: cwd))
        timeouts.append(timeout)
        if let duration { try? await Task.sleep(for: duration) }
        if let failure { throw failure }
    }
}
