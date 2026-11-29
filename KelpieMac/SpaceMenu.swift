import AppKit
import KelpieKit
import KelpieMacCore
import SwiftUI

extension SpaceState {
    /// The state as a colored character in front of the name. Images did not work: the
    /// menu items had them (checked in AppKit), but the menu on screen showed none.
    var marker: String {
        switch self {
        case .off: "⚪️"
        case .idle: "🟢"
        case .busy: "🟠"
        case .blocked: "🔴"
        }
    }
}

struct SpaceMenu: View {
    let model: AppModel

    /// "name – state", plus the agent's text shortened to fit a menu.
    private func title(for space: SpaceStatus, toggling: Bool) -> String {
        if toggling { return "\(space.state.marker) \(space.space) – …" }
        var title = "\(space.state.marker) \(space.space) – \(space.stateLabel)"
        if let hint = space.hint {
            let short = hint.count > 60 ? hint.prefix(59) + "…" : Substring(hint)
            title += ": \(short)"
        }
        return title
    }
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let store = model.store
        switch model.link.state {
        case let .connected(peer):
            Text("iPad verbunden" + (peer.map { " (\($0))" } ?? ""))
        case let .versionMismatch(theirs):
            Text("iPad verbunden, aber Versionen passen nicht: Mac \(DeckProtocol.version), iPad \(theirs). Vom iPad wird nichts geschaltet.")
        case .searching, .stopped:
            Text("iPad nicht verbunden")
        }
        Divider()
        if let problem = model.setupProblem ?? store.listError {
            Text(problem)
            Divider()
        }
        if let problem = model.configFile.problem {
            Text(problem)
            Divider()
        }
        if store.spaces.isEmpty {
            Text(store.hasLoaded ? "Keine Spaces in hc ls" : "Lade Spaces …")
        } else {
            let active = store.spaces.filter { $0.state != .off }.count
            Text("\(active) von \(store.spaces.count) aktiv")
            ForEach(store.spaces) { space in
                Button {
                    model.toggle(space)
                } label: {
                    Text(title(for: space, toggling: store.toggling.contains(space.space)))
                }
                .disabled(store.toggling.contains(space.space))
            }
        }
        Divider()
        Button("Konfigurationsdatei öffnen") { model.openConfigFile() }
        Button("Einstellungen …") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Kelpie beenden") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
