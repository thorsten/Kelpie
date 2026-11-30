import Foundation

/// Why something failed, in a form both apps can put into the user's language. It
/// travels in `result` next to the English `message` (SPEC.md 4), which stays for
/// versions that do not know `problem`.
public struct SpaceProblem: Codable, Sendable, Equatable {
    /// The kinds this version has a text for. On the wire `code` is a plain string, so
    /// a newer kind does not break an older app; it then shows `message`.
    public enum Code: String, Sendable, CaseIterable {
        case unknownSpace = "unknown_space"
        case busy
        case blocked
        case inProgress = "in_progress"
        case noFreeShell = "no_free_shell"
        case stillWorking = "still_working"
        /// Some agents of the space could not be stopped; `parts` says which and why.
        case partial
        /// An agent kept working after an interrupt that was meant to leave it running.
        case notInterrupted = "not_interrupted"
        /// Some working agents could not be interrupted; `parts` says which and why.
        case partialInterrupt = "partial_interrupt"
        /// Some of several spaces could not be stopped; `parts` says which and why.
        case stopIdlePartial = "stop_idle_partial"
        /// A restart stopped the space, but no shell came back to its prompt in time.
        case restartNoPrompt = "restart_no_prompt"
        case hcBlocked = "hc_blocked"
        case hcNotFound = "hc_not_found"
        case hcFailed = "hc_failed"
        case hcNotRunnable = "hc_not_runnable"
        case hcTimeout = "hc_timeout"
        case hcUnexpected = "hc_unexpected"
        case hookFailed = "hook_failed"
        case hookTimeout = "hook_timeout"
        /// An action's command ended with an error; `action` is its name.
        case actionFailed = "action_failed"
        case actionTimeout = "action_timeout"
        /// The space has no action of that name (any more).
        case unknownAction = "unknown_action"
        /// An action already runs for the space.
        case actionRunning = "action_running"
        /// The space has no agent of that name (any more); `action` is the name.
        case unknownAgent = "unknown_agent"
        /// The space was to be started with a named agent, but an agent runs in it.
        case alreadyRunning = "already_running"
        case configInvalid = "config_invalid"
        case versionMismatch = "version_mismatch"
        case noHello = "no_hello"
    }

    public var code: String
    /// The same in English, complete in itself.
    public var message: String
    /// The space it happened in, where the problem is one of several spaces'.
    public var space: String?
    /// The terminal it happened in, where one is meant.
    public var terminal: String?
    /// The hook that failed.
    public var command: String?
    /// The name of the action that is meant.
    public var action: String?
    /// Text that is shown as it is: what `hc` or a hook said, a path, a number.
    public var detail: String?
    public var parts: [SpaceProblem]?

    public init(
        _ code: Code, message: String, space: String? = nil, terminal: String? = nil,
        command: String? = nil, action: String? = nil, detail: String? = nil,
        parts: [SpaceProblem]? = nil
    ) {
        self.action = action
        self.code = code.rawValue
        self.message = message
        self.space = space
        self.terminal = terminal
        self.command = command
        self.detail = detail
        self.parts = parts
    }

    /// The problem in the given language. A code this version does not know comes out
    /// as its English `message`.
    public func text(_ l: Language) -> String {
        let detail = detail ?? ""
        let command = command ?? ""
        let action = action ?? ""
        switch Code(rawValue: code) {
        case nil:
            return message
        case .unknownSpace:
            return l.pick("Diesen Space gibt es nicht mehr.", "This space no longer exists.")
        case .busy:
            return l.pick(
                "Der Agent arbeitet noch. Zum Beenden bitte bestätigen.",
                "The agent is still working. Confirm to stop it."
            )
        case .blocked:
            return l.pick(
                "Der Agent wartet auf dich. Zum Beenden bitte bestätigen.",
                "The agent is waiting for you. Confirm to stop it."
            )
        case .inProgress:
            return l.pick("Der Space wird gerade schon geschaltet.", "The space is already being toggled.")
        case .noFreeShell:
            return l.pick(
                "Kein freier Shell-Tab: In jedem läuft ein Programm.",
                "No free shell tab: every shell runs a program."
            )
        case .stillWorking:
            return l.pick(
                "Der Agent arbeitet nach dem Unterbrechen weiter und wurde nicht beendet.",
                "The agent kept working after the interrupt and was not stopped."
            )
        case .notInterrupted:
            return l.pick(
                "Der Agent arbeitet nach dem Unterbrechen weiter.",
                "The agent kept working after the interrupt."
            )
        case .partial, .partialInterrupt:
            let reasons = (parts ?? []).map { part in
                (part.terminal.map { "\($0): " } ?? "") + part.text(l)
            }
            let summary = code == Code.partial.rawValue
                ? l.pick("Nicht vollständig beendet.", "Not stopped completely.")
                : l.pick("Nicht alle Agenten unterbrochen.", "Not every agent was interrupted.")
            return ([summary] + reasons).joined(separator: " ")
        case .stopIdlePartial:
            let reasons = (parts ?? []).map { part in
                (part.space.map { "\($0): " } ?? "") + part.text(l)
            }
            return ([l.pick("Nicht alle Spaces wurden beendet.", "Not every space was stopped.")] + reasons)
                .joined(separator: " ")
        case .restartNoPrompt:
            return l.pick(
                "Der Space wurde beendet, aber kein Shell-Tab ist frei geworden. Der Agent wurde nicht neu gestartet.",
                "The space was stopped, but no shell tab became free. The agent was not started again."
            )
        case .hcBlocked:
            return l.pick(
                "Der Agent ist blockiert und nimmt keine Eingabe an.",
                "The agent is blocked and takes no input."
            )
        case .hcNotFound:
            return l.pick("Das Terminal gibt es nicht mehr.", "The terminal no longer exists.")
        case .hcFailed:
            return l.pick("hc meldet einen Fehler: \(detail)", "hc reports an error: \(detail)")
        case .hcNotRunnable:
            return l.pick("hc lässt sich nicht starten (\(detail)).", "hc cannot be started (\(detail)).")
        case .hcTimeout:
            return l.pick(
                "hc hat nicht rechtzeitig geantwortet (hc \(detail)).",
                "hc did not answer in time (hc \(detail))."
            )
        case .hcUnexpected:
            return l.pick(
                "hc hat etwas Unerwartetes ausgegeben (hc \(detail)).",
                "hc printed something unexpected (hc \(detail))."
            )
        case .hookFailed:
            return l.pick(
                "Der Hook „\(command)“ ist fehlgeschlagen: \(detail)",
                "The hook '\(command)' failed: \(detail)"
            )
        case .hookTimeout:
            return l.pick(
                "Der Hook „\(command)“ hat nach \(detail) s kein Ergebnis geliefert.",
                "The hook '\(command)' gave no result within \(detail) s."
            )
        case .actionFailed:
            return detail.isEmpty
                ? l.pick("„\(action)“ ist fehlgeschlagen.", "'\(action)' failed.")
                : l.pick("„\(action)“ ist fehlgeschlagen: \(detail)", "'\(action)' failed: \(detail)")
        case .actionTimeout:
            return l.pick(
                "„\(action)“ hat nach \(detail) s kein Ergebnis geliefert und wurde beendet.",
                "'\(action)' gave no result within \(detail) s and was ended."
            )
        case .unknownAction:
            return l.pick(
                "Die Aktion „\(action)“ gibt es für diesen Space nicht mehr.",
                "This space no longer has the action '\(action)'."
            )
        case .actionRunning:
            return l.pick(
                "Für diesen Space läuft schon „\(action)“.", "'\(action)' already runs for this space."
            )
        case .unknownAgent:
            return l.pick(
                "Den Agent „\(action)“ gibt es für diesen Space nicht mehr.",
                "This space no longer has the agent '\(action)'."
            )
        case .alreadyRunning:
            return l.pick(
                "In diesem Space läuft schon ein Agent; „\(action)“ wurde nicht gestartet.",
                "An agent already runs in this space; '\(action)' was not started."
            )
        case .configInvalid:
            return l.pick("spaces.json ist nicht gültig: \(detail)", "spaces.json is not valid: \(detail)")
        case .versionMismatch:
            return l.pick(
                "Die Protokollversionen der beiden Apps passen nicht zusammen.",
                "The protocol versions of the two apps do not match."
            )
        case .noHello:
            return l.pick("Das Gerät am Kabel hat sich noch nicht gemeldet.", "The device on the cable has not said hello yet.")
        }
    }
}
