import AppKit
import KelpieKit
import KelpieMacCore
import SwiftUI

extension SpaceState {
    var color: NSColor {
        switch self {
        case .off: .systemGray
        case .idle: .systemGreen
        case .busy: .systemOrange
        case .blocked: .systemRed
        }
    }

    /// A colored dot. Menus draw template images in one color, so this is a real image.
    var dot: NSImage {
        let color = color
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

struct SpaceMenu: View {
    let model: AppModel

    /// "name – state", plus the agent's text shortened to fit a menu.
    private func title(for space: SpaceStatus, toggling: Bool) -> String {
        if toggling { return "\(space.space) – …" }
        var title = "\(space.space) – \(space.stateLabel)"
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
                    // A menu shows an image only as the icon of a Label.
                    Label {
                        Text(title(for: space, toggling: store.toggling.contains(space.space)))
                    } icon: {
                        Image(nsImage: space.state.dot)
                    }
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
