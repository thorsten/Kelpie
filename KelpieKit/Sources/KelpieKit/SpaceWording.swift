import Foundation

/// The words both apps show for a space, in both languages. Kept in one place so the
/// Mac menu and the iPad buttons cannot drift apart.
extension SpaceState {
    public func label(_ language: Language) -> String {
        switch self {
        case .off: language.pick("aus", "off")
        case .idle: language.pick("bereit", "ready")
        case .busy: language.pick("arbeitet", "working")
        case .blocked: language.pick("blockiert", "blocked")
        }
    }
}

extension AgentStatus {
    /// The agent's state in one word, as for a space.
    public func stateLabel(_ language: Language) -> String {
        hasError ? language.pick("Fehler", "Error") : state.label(language)
    }

    /// The line under the agent's name: its own text, or for a blocked agent without
    /// text what it waits for.
    public func hint(_ language: Language) -> String? {
        if let detail { return detail }
        guard state == .blocked else { return nil }
        if hasError { return language.pick("meldet einen Fehler", "reports an error") }
        return Wording.waiting(for: kind, language)
    }

    /// Where the agent runs: "Tab 2". Nil when the Mac did not say.
    public func place(_ language: Language) -> String? {
        tab.map { "Tab \($0)" }
    }
}

extension SpaceStatus {
    /// The state in one word. `blocked` covers two cases with a word each.
    public func stateLabel(_ language: Language) -> String {
        hasError ? language.pick("Fehler", "Error") : state.label(language)
    }

    /// The state and, if known, for how long: "blocked · 4 min". A space that is off
    /// shows no time, and neither does the first minute.
    public func stateLabel(_ language: Language, secondsInState: Int?) -> String {
        let label = stateLabel(language)
        guard state != .off, let secondsInState,
              let time = Wording.duration(seconds: secondsInState, language)
        else { return label }
        return "\(label) · \(time)"
    }

    /// The line under the name: the agent's own text, or for a blocked agent without
    /// text what it waits for.
    public func hint(_ language: Language) -> String? {
        if let detail { return detail }
        guard state == .blocked else { return nil }
        if hasError { return language.pick("meldet einen Fehler", "reports an error") }
        return Wording.waiting(for: leadingAgent?.kind, language)
    }

    /// Title and text of the question asked before a space in this state is stopped.
    /// With `canInterrupt` the text of a working space also explains the second choice.
    public func stopQuestion(
        _ language: Language, canInterrupt: Bool = false
    ) -> (title: String, text: String) {
        let interrupted = language.pick(
            "Der Agent wird unterbrochen und dann beendet.",
            "The agent will be interrupted and then stopped."
        )
        if hasError {
            return (language.pick("\(space) meldet einen Fehler.", "\(space) reports an error."), interrupted)
        }
        if state == .blocked {
            return (
                language.pick("\(space) wartet auf dich.", "\(space) is waiting for you."),
                language.pick(
                    "Die offene Frage wird abgebrochen und der Agent beendet.",
                    "The open question will be cancelled and the agent stopped."
                )
            )
        }
        let both = language.pick(
            "Beenden unterbricht den Agenten und beendet ihn. Nur unterbrechen hält an, was er gerade tut; der Agent bleibt und wartet auf deine nächste Eingabe.",
            "Stopping interrupts the agent and ends it. Interrupt only halts what it is doing; the agent stays and waits for your next input."
        )
        return (
            language.pick("\(space) arbeitet noch.", "\(space) is still working."),
            canInterrupt ? both : interrupted
        )
    }
}

extension SpaceStatus {
    /// Title and text of the question asked before a space in this state is restarted.
    public func restartQuestion(_ language: Language) -> (title: String, text: String) {
        let title = stopQuestion(language).title
        if state == .blocked && !hasError {
            return (title, language.pick(
                "Die offene Frage wird abgebrochen, der Agent beendet und neu gestartet.",
                "The open question will be cancelled, the agent stopped and started again."
            ))
        }
        return (title, language.pick(
            "Der Agent wird unterbrochen, beendet und neu gestartet.",
            "The agent will be interrupted, stopped and started again."
        ))
    }
}

/// Words that are the same wherever they appear.
public enum Wording {
    public static func activeCount(_ active: Int, of total: Int, _ language: Language) -> String {
        language.pick("\(active) von \(total) aktiv", "\(active) of \(total) active")
    }

    /// The name of the kind of device with the buttons, from `device` in its `hello`.
    /// Without one it is an iPad: older apps ran on nothing else.
    public static func device(_ kind: String?) -> String {
        kind == DeckProtocol.devicePhone ? "iPhone" : "iPad"
    }

    /// What a blocked agent waits for, by its `kind`.
    public static func waiting(for kind: String?, _ language: Language) -> String {
        switch kind {
        case "permission": language.pick("wartet auf eine Erlaubnis", "waiting for permission")
        case "question": language.pick("wartet auf eine Antwort", "waiting for an answer")
        case "auth": language.pick("wartet auf eine Anmeldung", "waiting for sign-in")
        default: language.pick("wartet auf dich", "waiting for you")
        }
    }

    /// "3 Agents", the same word in both languages.
    public static func agentCount(_ count: Int) -> String {
        "\(count) Agents"
    }

    /// The heading above the agents a space can be started with instead of its usual one.
    public static func startWith(_ language: Language) -> String {
        language.pick("Starten mit", "Start with")
    }

    /// The entry that opens the list of a space's agents.
    public static func showAgents(_ language: Language) -> String {
        language.pick("Agents anzeigen", "Show agents")
    }

    /// A button that closes a sheet.
    public static func done(_ language: Language) -> String {
        language.pick("Fertig", "Done")
    }

    /// A time span in at most two units: "4 min", "1 h 5 min", "2 d 3 h". Nil below a
    /// minute.
    public static func duration(seconds: Int, _ language: Language) -> String? {
        let minutes = seconds / 60
        guard minutes >= 1 else { return nil }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
        }
        let days = hours / 24
        let rest = hours % 24
        let day = language.pick("\(days) T", "\(days) d")
        return rest == 0 ? day : "\(day) \(rest) h"
    }

    public static func stopAnyway(_ language: Language) -> String {
        language.pick("Trotzdem beenden", "Stop anyway")
    }

    /// The button that stops every space whose agents are all idle.
    public static func stopIdle(_ language: Language) -> String {
        language.pick("Alle bereiten Spaces beenden", "Stop all ready spaces")
    }

    /// Title and text of the question asked before that; `names` are the spaces meant.
    public static func stopIdleQuestion(_ names: [String], _ language: Language) -> (title: String, text: String) {
        let title = names.count == 1
            ? language.pick("1 bereiten Space beenden?", "Stop 1 ready space?")
            : language.pick("\(names.count) bereite Spaces beenden?", "Stop \(names.count) ready spaces?")
        let rest = language.pick(
            "Spaces, die arbeiten oder auf dich warten, bleiben unberührt.",
            "Spaces that work or wait for you are left alone."
        )
        return (title, names.joined(separator: ", ") + "\n\n" + rest)
    }

    public static func stop(_ language: Language) -> String {
        language.pick("Beenden", "Stop")
    }

    public static func restart(_ language: Language) -> String {
        language.pick("Neu starten", "Restart")
    }

    public static func restartAnyway(_ language: Language) -> String {
        language.pick("Trotzdem neu starten", "Restart anyway")
    }

    public static func interruptOnly(_ language: Language) -> String {
        language.pick("Nur unterbrechen", "Interrupt only")
    }

    /// The heading over the actions of a space.
    public static func actions(_ language: Language) -> String {
        language.pick("Aktionen", "Actions")
    }

    /// What is shown while an action runs.
    public static func actionRunning(_ name: String) -> String {
        "▶ \(name) …"
    }

    /// The short note after an action that ended without an error.
    public static func actionDone(_ name: String, _ language: Language) -> String {
        language.pick("„\(name)“ ist fertig.", "'\(name)' is done.")
    }

    /// The short note after an action was typed into a shell tab. How it ends is to be
    /// seen there.
    public static func actionTyped(_ name: String, _ language: Language) -> String {
        language.pick("„\(name)“ läuft in einem Tab.", "'\(name)' runs in a tab.")
    }

    public static func cancel(_ language: Language) -> String {
        language.pick("Abbrechen", "Cancel")
    }
}
