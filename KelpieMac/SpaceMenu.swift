import AppKit
import KelpieKit
import KelpieMacCore
import SwiftUI

extension SpaceState {
    /// The German labels shared with the iPad app.
    var label: String {
        switch self {
        case .off: "aus"
        case .idle: "bereit"
        case .busy: "arbeitet"
        }
    }

    var color: NSColor {
        switch self {
        case .off: .systemGray
        case .idle: .systemGreen
        case .busy: .systemOrange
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
                    Image(nsImage: space.state.dot)
                    Text("\(space.space) – \(store.toggling.contains(space.space) ? "…" : space.state.label)")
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
