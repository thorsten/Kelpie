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
        switch leadingAgent?.kind {
        case "permission": return language.pick("wartet auf eine Erlaubnis", "waiting for permission")
        case "question": return language.pick("wartet auf eine Antwort", "waiting for an answer")
        case "auth": return language.pick("wartet auf eine Anmeldung", "waiting for sign-in")
        default: return language.pick("wartet auf dich", "waiting for you")
        }
    }

    /// Title and text of the question asked before a space in this state is stopped.
    public func stopQuestion(_ language: Language) -> (title: String, text: String) {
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
        return (language.pick("\(space) arbeitet noch.", "\(space) is still working."), interrupted)
    }
}

/// Words that are the same wherever they appear.
public enum Wording {
    public static func activeCount(_ active: Int, of total: Int, _ language: Language) -> String {
        language.pick("\(active) von \(total) aktiv", "\(active) of \(total) active")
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

    public static func cancel(_ language: Language) -> String {
        language.pick("Abbrechen", "Cancel")
    }
}
