import Foundation
import KelpieKit

public struct ToggleOutcome: Sendable, Equatable {
    public var ok: Bool
    /// English, as it goes into the `result` message.
    public var message: String
    /// On failure, the same in a form that can be shown in the user's language; nil
    /// for an error Kelpie has no words for.
    public var problem: SpaceProblem?
    /// The hook that failed, with what it printed. For the Mac only: it is not part of
    /// the `result` message.
    public var hookError: HookError?

    public init(ok: Bool, message: String, problem: SpaceProblem? = nil, hookError: HookError? = nil) {
        self.ok = ok
        self.message = message
        self.problem = problem
        self.hookError = hookError
    }

    /// A failure with the texts of a known problem.
    public init(_ problem: SpaceProblem) {
        self.init(ok: false, message: problem.message, problem: problem)
    }

    /// A failure from whatever was thrown.
    public init(failure error: any Error) {
        self.init(
            ok: false, message: error.localizedDescription, problem: SpaceProblem(error),
            hookError: error as? HookError
        )
    }

    /// What to show the user for a failure.
    public func text(_ language: Language) -> String {
        problem?.text(language) ?? message
    }
}

public enum SpaceError: Error, Equatable, Sendable, LocalizedError {
    case unknownSpace(String)
    case busy(String)
    case blocked(String)
    case inProgress(String)
    case noFreeShell(String)
    case stillWorking(terminal: String, status: String?)
    /// One problem per agent that could not be stopped, each with its `terminal`.
    case partial(space: String, problems: [SpaceProblem])
    /// After an interrupt that was meant to leave the agent running.
    case notInterrupted(terminal: String, status: String?)
    case notAllInterrupted(space: String, problems: [SpaceProblem])
    /// A restart stopped the space but found no shell at its prompt to start in.
    case notRestarted(String)
    case unknownAction(space: String, action: String)
    /// `running` is the action that already runs for the space.
    case actionRunning(space: String, running: String)
    case unknownAgent(space: String, agent: String)
    /// The space was to be started with a named agent, but an agent runs in it.
    case alreadyRunning(space: String, agent: String)

    public var errorDescription: String? {
        switch self {
        case let .unknownSpace(space): "unknown space '\(space)'"
        case let .busy(space): "'\(space)' is busy; confirm to stop it anyway"
        case let .blocked(space): "'\(space)' waits for an answer; confirm to stop it anyway"
        case let .inProgress(space): "'\(space)' is already being toggled"
        case let .noFreeShell(space): "no free shell tab in '\(space)': every shell runs a program"
        case let .stillWorking(terminal, status):
            "\(terminal) is still \(status ?? "working") after the interrupt; '/exit' was not sent"
        case let .partial(space, problems):
            "'\(space)' was not stopped completely: "
                + problems.map { "\($0.terminal ?? "?"): \($0.message)" }.joined(separator: "; ")
        case let .notInterrupted(terminal, status):
            "\(terminal) is still \(status ?? "working") after the interrupt"
        case let .unknownAction(space, action): "'\(space)' has no action '\(action)'"
        case let .actionRunning(space, running): "'\(running)' already runs for '\(space)'"
        case let .unknownAgent(space, agent): "'\(space)' has no agent '\(agent)'"
        case let .alreadyRunning(space, agent):
            "an agent already runs in '\(space)'; '\(agent)' was not started"
        case let .notRestarted(space):
            "'\(space)' was stopped, but no shell came back to its prompt; the agent was not started again"
        case let .notAllInterrupted(space, problems):
            "not every agent in '\(space)' was interrupted: "
                + problems.map { "\($0.terminal ?? "?"): \($0.message)" }.joined(separator: "; ")
        }
    }
}

/// Starts and stops the agents of a space (SPEC.md 5.2 and 5.3).
public actor SpaceController {
    public static let exitCommand = "/exit"

    private let hc: any HcClient
    private let hooks: any HookRunner
    private let config: @Sendable () throws -> SpacesConfig
    private let fallbackAgent: @Sendable () -> String
    private var inProgress: Set<String> = []
    /// The action that runs for a space, by the space's name. One at a time per space;
    /// toggles are not held up by it.
    private var runningActions: [String: String] = [:]
    /// A restart looks this often whether the shell is back at its prompt, for this long.
    private let restartPoll: Duration
    private let restartTimeout: Duration

    public init(
        hc: any HcClient, hooks: any HookRunner,
        config: @escaping @Sendable () throws -> SpacesConfig = { SpacesConfig() },
        fallbackAgent: @escaping @Sendable () -> String = { SpacesConfig.builtInAgent },
        restartPoll: Duration = .milliseconds(500), restartTimeout: Duration = .seconds(30)
    ) {
        self.restartPoll = restartPoll
        self.restartTimeout = restartTimeout
        self.hc = hc
        self.hooks = hooks
        self.config = config
        self.fallbackAgent = fallbackAgent
    }

    /// Longest `msg` passed on; the rest is cut off.
    public static let maxMessageLength = 200

    public func spaces() async throws -> [Space] {
        Space.spaces(from: try await hc.listTerminals())
    }

    /// The spaces with what `hc ls` leaves out: each agent's short text, the reason it
    /// is blocked, its progress and since when it has its status, fetched with one
    /// `hc get` per agent.
    public func spacesWithDetails() async throws -> [Space] {
        var terminals = try await hc.listTerminals()
        for index in terminals.indices where terminals[index].isAgent && terminals[index].where != nil {
            // A terminal that vanished since `hc ls`, or any other failure, costs only
            // the extra text.
            guard let detail = try? await hc.get(terminals[index].address),
                  let status = detail.status,
                  // Text from another state than the one `hc ls` reported would mislead.
                  status.state == terminals[index].status
            else { continue }
            terminals[index].statusSince = detail.statusMs.map { $0 / 1000 }
            terminals[index].msg = status.msg.map { String($0.prefix(Self.maxMessageLength)) }
            terminals[index].kind = status.kind
            terminals[index].progress = status.progress
        }
        return Space.spaces(from: terminals)
    }

    private func space(named name: String) async throws -> Space {
        // Only spaces from the current `hc ls` are ever touched (SPEC.md 7).
        guard let space = try await spaces().first(where: { $0.name == name }) else {
            throw SpaceError.unknownSpace(name)
        }
        return space
    }

    /// `up` if no agent runs in the space, else `down`. Never throws: the outcome
    /// carries the error text for the `result` message.
    public func toggle(space name: String, force: Bool) async -> ToggleOutcome {
        await change(name, interrupting: force ? [.busy, .blocked] : [], mayStart: true)
    }

    /// Stops the space's agents and never starts one: a space without an agent is left
    /// as it is and counts as done. For a button that says "stop" and may be pressed
    /// long after it was shown. `interrupting` names the states in which an agent may
    /// be interrupted for it; in any other state that needs it, the stop is refused.
    public func stop(space name: String, interrupting: Set<SpaceState>) async -> ToggleOutcome {
        await change(name, interrupting: interrupting, mayStart: false)
    }

    /// Stops the space, waits until a shell of it sits at its prompt, and starts it
    /// again: `down` with its hook, then `up` with its hook. `force` as for a toggle. A
    /// space without an agent is simply started.
    public func restart(space name: String, force: Bool) async -> ToggleOutcome {
        guard inProgress.insert(name).inserted else {
            return ToggleOutcome(failure: SpaceError.inProgress(name))
        }
        defer { inProgress.remove(name) }
        do {
            var space = try await space(named: name)
            if space.state.needsForce && !force {
                throw space.state == .blocked ? SpaceError.blocked(name) : SpaceError.busy(name)
            }
            var steps: [String] = []
            if !space.agents.isEmpty {
                steps.append(try await down(space))
                space = try await spaceAtPrompt(named: name)
            }
            steps.append(try await up(space))
            return ToggleOutcome(ok: true, message: steps.joined(separator: "; "))
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    /// Runs the action of that name from spaces.json in the space's folder, whatever the
    /// space's state. The command comes from the configuration as it is now; a name
    /// that is not in it runs nothing. Never throws.
    public func runAction(_ action: String, space name: String) async -> ToggleOutcome {
        if let running = runningActions[name] {
            return ToggleOutcome(failure: SpaceError.actionRunning(space: name, running: running))
        }
        runningActions[name] = action
        defer { runningActions[name] = nil }
        do {
            let space = try await space(named: name)
            guard let found = try config().actions(for: name).first(where: { $0.name == action }) else {
                throw SpaceError.unknownAction(space: name, action: action)
            }
            if found.isTyped {
                // The agent starts in the lowest free shell; an action takes the
                // highest, so the two stay out of each other's way where they can.
                var target: HcTerminal?
                for shell in space.freeShells.reversed() where try await hc.get(shell.address).isAtPrompt {
                    target = shell
                    break
                }
                guard let shell = target else { throw SpaceError.noFreeShell(name) }
                try await hc.send(shell.address, text: found.run)
                return ToggleOutcome(ok: true, message: "typed '\(action)' into \(shell.address)")
            }
            do {
                try await hooks.run(found.run, cwd: space.cwd, timeout: HookTimeout.action)
            } catch let error as HookError {
                // In the action's name: the command itself is the Mac's business.
                let problem = error.timeoutSeconds.map {
                    SpaceProblem(
                        .actionTimeout, message: "action '\(action)' gave no result within \($0) s",
                        action: action, detail: String($0)
                    )
                } ?? SpaceProblem(
                    .actionFailed, message: "action '\(action)' failed: \(error.reason)",
                    action: action, detail: error.reason
                )
                return ToggleOutcome(ok: false, message: problem.message, problem: problem, hookError: error)
            }
            return ToggleOutcome(ok: true, message: "ran '\(action)' for '\(name)'")
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    /// The space once its agents are gone and one of its shells waits at the prompt.
    /// After `/exit` that takes a moment: the agent has to end and the Box to shut down.
    private func spaceAtPrompt(named name: String) async throws -> Space {
        let deadline = ContinuousClock.now + restartTimeout
        while true {
            let space = try await space(named: name)
            if space.agents.isEmpty {
                for shell in space.freeShells where (try? await hc.get(shell.address).isAtPrompt) == true {
                    return space
                }
            }
            guard ContinuousClock.now < deadline else { throw SpaceError.notRestarted(name) }
            try await Task.sleep(for: restartPoll)
        }
    }

    /// Interrupts the agents of the space that work, and leaves them running: no
    /// `/exit`, no hook. An agent that is idle is not touched, and neither is one that
    /// waits for a person, whose open question an interrupt would cancel.
    public func interrupt(space name: String) async -> ToggleOutcome {
        guard inProgress.insert(name).inserted else {
            return ToggleOutcome(failure: SpaceError.inProgress(name))
        }
        defer { inProgress.remove(name) }
        do {
            let space = try await space(named: name)
            let working = space.agents.filter { !$0.isIdle && !$0.needsPerson }
            guard !working.isEmpty else {
                return ToggleOutcome(ok: true, message: "no agent works in '\(name)'")
            }
            var problems: [SpaceProblem] = []
            for agent in working {
                do {
                    _ = try await hc.interrupt(agent.address)
                    let wait = try await hc.wait(agent.address)
                    guard wait.ended else {
                        throw SpaceError.notInterrupted(terminal: agent.address, status: wait.status)
                    }
                } catch {
                    var problem = SpaceProblem(error)
                        ?? SpaceProblem(.hcFailed, message: error.localizedDescription, detail: error.localizedDescription)
                    problem.terminal = agent.address
                    problems.append(problem)
                }
            }
            guard problems.isEmpty else {
                throw SpaceError.notAllInterrupted(space: name, problems: problems)
            }
            return ToggleOutcome(
                ok: true, message: "interrupted \(working.map(\.address).joined(separator: ", "))"
            )
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    private func change(
        _ name: String, interrupting: Set<SpaceState>, mayStart: Bool
    ) async -> ToggleOutcome {
        guard inProgress.insert(name).inserted else {
            return ToggleOutcome(failure: SpaceError.inProgress(name))
        }
        defer { inProgress.remove(name) }
        do {
            let space = try await space(named: name)
            if space.state.needsForce && !interrupting.contains(space.state) {
                throw space.state == .blocked ? SpaceError.blocked(name) : SpaceError.busy(name)
            }
            if space.agents.isEmpty {
                guard mayStart else {
                    return ToggleOutcome(ok: true, message: "no agent runs in '\(name)'")
                }
                return ToggleOutcome(ok: true, message: try await up(space))
            }
            return ToggleOutcome(ok: true, message: try await down(space))
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    /// Starts a space that is off with the named agent from the configuration instead
    /// of its usual one: the `up` hook, then the agent's command in the first free
    /// shell. Refused when an agent runs in the space already. Never throws.
    public func start(space name: String, with agent: String) async -> ToggleOutcome {
        guard inProgress.insert(name).inserted else {
            return ToggleOutcome(failure: SpaceError.inProgress(name))
        }
        defer { inProgress.remove(name) }
        do {
            let space = try await space(named: name)
            guard space.agents.isEmpty else {
                throw SpaceError.alreadyRunning(space: name, agent: agent)
            }
            // The command comes from the configuration; the name is all that was sent.
            guard let command = try config().namedAgents(for: name).first(where: { $0.name == agent })?.run else {
                throw SpaceError.unknownAgent(space: name, agent: agent)
            }
            return ToggleOutcome(ok: true, message: try await up(space, command: command))
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    /// Starts the space's usual agent and never stops one: a space where an agent runs
    /// is left as it is and counts as done. For an automation that says "start" and
    /// may run in any state. Never throws.
    public func start(space name: String) async -> ToggleOutcome {
        guard inProgress.insert(name).inserted else {
            return ToggleOutcome(failure: SpaceError.inProgress(name))
        }
        defer { inProgress.remove(name) }
        do {
            return ToggleOutcome(ok: true, message: try await up(try await space(named: name)))
        } catch {
            return ToggleOutcome(failure: error)
        }
    }

    public func up(space name: String) async throws -> String {
        try await up(try await space(named: name))
    }

    public func down(space name: String) async throws -> String {
        try await down(try await space(named: name))
    }

    /// `command` is a named agent's; without one the space's usual agent starts.
    private func up(_ space: Space, command named: String? = nil) async throws -> String {
        if let running = space.agents.first {
            return "agent already runs in \(running.address)"
        }
        // An invalid spaces.json stops here: guessing defaults could start the wrong agent.
        let config = try config()
        if let hook = config.hook(.up, for: space.name) {
            try await hooks.run(hook, cwd: space.cwd)
        }
        guard let command = named ?? config.agentCommand(for: space.name, fallback: fallbackAgent()) else {
            return "no agent configured for '\(space.name)'"
        }
        // `hc ls` lists a shell that runs a program as a free shell too; only
        // `hc get` shows whether it sits at the prompt.
        var target: HcTerminal?
        for shell in space.freeShells where try await hc.get(shell.address).isAtPrompt {
            target = shell
            break
        }
        guard let shell = target else {
            throw SpaceError.noFreeShell(space.name)
        }
        try await hc.send(shell.address, text: command)
        return "started '\(command)' in \(shell.address)"
    }

    private func down(_ space: Space) async throws -> String {
        let config = try config()
        var stopped: [String] = []
        var problems: [SpaceProblem] = []
        for agent in space.agents {
            do {
                if !agent.isIdle {
                    _ = try await hc.interrupt(agent.address)
                    let wait = try await hc.wait(agent.address)
                    guard wait.ended else {
                        throw SpaceError.stillWorking(terminal: agent.address, status: wait.status)
                    }
                }
                try await hc.send(agent.address, text: Self.exitCommand)
                stopped.append(agent.address)
            } catch {
                var problem = SpaceProblem(error)
                    // An error without words of its own: hc's text is all there is.
                    ?? SpaceProblem(.hcFailed, message: error.localizedDescription, detail: error.localizedDescription)
                problem.terminal = agent.address
                problems.append(problem)
            }
        }
        // The hook tears down what the agents use; it does not run under an agent
        // that could not be stopped.
        guard problems.isEmpty else {
            throw SpaceError.partial(space: space.name, problems: problems)
        }
        if let hook = config.hook(.down, for: space.name) {
            try await hooks.run(hook, cwd: space.cwd)
        }
        return stopped.isEmpty
            ? "no agent runs in '\(space.name)'"
            : "sent '\(Self.exitCommand)' to \(stopped.joined(separator: ", "))"
    }
}
