import Foundation

/// The German words both apps show for a space. Kept in one place so the Mac menu and
/// the iPad buttons cannot drift apart.
extension SpaceState {
    public var label: String {
        switch self {
        case .off: "aus"
        case .idle: "bereit"
        case .busy: "arbeitet"
        case .blocked: "blockiert"
        }
    }
}

extension SpaceStatus {
    /// The state in one word. `blocked` covers two cases with a word each.
    public var stateLabel: String { hasError ? "Fehler" : state.label }

    /// The line under the name: the agent's own text, or for a blocked agent without
    /// text what it waits for.
    public var hint: String? {
        if let detail { return detail }
        guard state == .blocked else { return nil }
        if hasError { return "meldet einen Fehler" }
        switch leadingAgent?.kind {
        case "permission": return "wartet auf eine Erlaubnis"
        case "question": return "wartet auf eine Antwort"
        case "auth": return "wartet auf eine Anmeldung"
        default: return "wartet auf dich"
        }
    }

    /// Title and text of the question asked before a space in this state is stopped.
    public var stopQuestion: (title: String, text: String) {
        if hasError {
            return ("\(space) meldet einen Fehler.", "Der Agent wird unterbrochen und dann beendet.")
        }
        return state == .blocked
            ? ("\(space) wartet auf dich.", "Die offene Frage wird abgebrochen und der Agent beendet.")
            : ("\(space) arbeitet noch.", "Der Agent wird unterbrochen und dann beendet.")
    }
}
