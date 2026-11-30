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
    @AppStorage(SettingsKey.language) private var languageSetting = "system"
    private var l: Language { Language(setting: languageSetting) }

    /// "name – state", plus the agent's text shortened to fit a menu.
    private func title(for space: SpaceStatus, toggling: Bool) -> String {
        if toggling { return "\(space.state.marker) \(space.space) – …" }
        var title = "\(space.state.marker) \(space.space) – \(space.stateLabel(l))"
        if let running = space.running { title += " · " + Wording.actionRunning(running) }
        if let hint = space.hint(l) {
            let short = hint.count > 60 ? hint.prefix(59) + "…" : Substring(hint)
            title += ": \(short)"
        }
        return title
    }
    @Environment(\.openSettings) private var openSettings

    /// A line cut to what a menu item shows comfortably; "Copy output" has all of it.
    private static func shortened(_ line: String) -> String {
        line.count > 100 ? line.prefix(99) + "…" : line
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        let store = model.store
        // One line per connected device: "iPad" or "iPhone", as the device said itself.
        if model.link.peers.isEmpty {
            Text(l.pick("Kein iPad oder iPhone verbunden", "No iPad or iPhone connected"))
        }
        ForEach(model.link.peers) { peer in
            let device = Wording.device(peer.device)
            if let theirs = peer.mismatchedVersion {
                Text(l.pick(
                    "\(device) verbunden, aber Versionen passen nicht: Mac \(DeckProtocol.version), \(device) \(theirs). Vom \(device) wird nichts geschaltet.",
                    "\(device) connected, but the versions do not match: Mac \(DeckProtocol.version), \(device) \(theirs). Nothing is toggled from the \(device)."
                ))
            } else {
                Text(l.pick("\(device) verbunden", "\(device) connected") + (peer.name.map { " (\($0))" } ?? ""))
            }
        }
        Divider()
        if model.hcNotFound {
            Text(l.pick(
                "hc wurde nicht gefunden. Bitte den Pfad in den Einstellungen eintragen.",
                "hc was not found. Please enter its path in the settings."
            ))
            Divider()
        } else if let problem = store.listError {
            Text(store.listProblem?.text(l) ?? problem)
            Divider()
        }
        if let version = model.hcVersionNotice {
            Menu(l.pick(
                "⚠️ hc \(version) ist nicht mit Kelpie geprüft",
                "⚠️ hc \(version) was not checked with Kelpie"
            )) {
                Text(l.pick(
                    "Diese Kelpie-Version wurde mit hc \(HcVersion.testedList) geprüft.",
                    "This version of Kelpie was checked with hc \(HcVersion.testedList)."
                ))
                Text(l.pick(
                    "Verhält sich etwas falsch, kann es an der anderen Version liegen.",
                    "If something misbehaves, the other version may be the reason."
                ))
                Divider()
                Button(l.pick("Hinweis für hc \(version) ausblenden", "Hide this note for hc \(version)")) {
                    model.dismissHcVersionNotice()
                }
            }
            Divider()
        }
        if let version = model.updateNotice {
            Menu(l.pick("Kelpie \(version) ist verfügbar", "Kelpie \(version) is available")) {
                Text(l.pick(
                    "Installiert ist Kelpie \(AppModel.installedVersion).",
                    "Installed is Kelpie \(AppModel.installedVersion)."
                ))
                Button(l.pick("Seite der Version öffnen", "Open the release page")) {
                    model.openReleasePage(of: version)
                }
                Divider()
                Button(l.pick("Hinweis für \(version) ausblenden", "Hide this note for \(version)")) {
                    model.dismissUpdateNotice()
                }
            }
            Divider()
        }
        if let problem = model.configFile.problem {
            Text(problem)
            Divider()
        }
        ForEach(store.hookFailures) { failure in
            // A submenu, so the output does not push the spaces down the menu.
            Menu(failure.action.map { action in
                l.pick(
                    "⚠️ \(failure.space): „\(action)“ fehlgeschlagen (\(Self.time(failure.date)))",
                    "⚠️ \(failure.space): '\(action)' failed (\(Self.time(failure.date)))"
                )
            } ?? l.pick(
                "⚠️ \(failure.space): Hook fehlgeschlagen (\(Self.time(failure.date)))",
                "⚠️ \(failure.space): hook failed (\(Self.time(failure.date)))"
            )) {
                Text("$ " + Self.shortened(failure.command))
                if failure.output.isEmpty {
                    Text(l.pick("Der Befehl hat nichts ausgegeben.", "The command printed nothing."))
                } else {
                    ForEach(Array(failure.output.enumerated()), id: \.offset) { line in
                        Text(Self.shortened(line.element))
                    }
                }
                Divider()
                Button(l.pick("Ausgabe kopieren", "Copy output")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        (["$ " + failure.command] + failure.output).joined(separator: "\n"), forType: .string
                    )
                }
                Button(l.pick("Hinweis entfernen", "Remove this note")) {
                    store.dismiss(failure)
                }
            }
        }
        if !store.hookFailures.isEmpty { Divider() }
        ForEach(model.idleStopper.notes) { note in
            Menu(l.pick(
                "💤 \(note.space): nach \(note.hours) h ohne Arbeit beendet (\(Self.time(note.date)))",
                "💤 \(note.space): stopped after \(note.hours) h without work (\(Self.time(note.date)))"
            )) {
                Text(l.pick(
                    "Die Grenze steht in den Einstellungen unter „Spaces“.",
                    "The limit is set in the settings under “Spaces”."
                ))
                Divider()
                Button(l.pick("Hinweis entfernen", "Remove this note")) {
                    model.idleStopper.dismiss(note.space)
                }
            }
        }
        if !model.idleStopper.notes.isEmpty { Divider() }
        if store.spaces.isEmpty {
            Text(store.hasLoaded
                ? l.pick("Keine Spaces in hc ls", "No spaces in hc ls")
                : l.pick("Lade Spaces …", "Loading spaces …"))
        } else {
            let active = store.spaces.filter { $0.state != .off }.count
            Text(Wording.activeCount(active, of: store.spaces.count, l))
            ForEach(store.spaces) { space in
                Button {
                    model.toggle(space)
                } label: {
                    Text(title(for: space, toggling: store.toggling.contains(space.space)))
                }
                .disabled(store.toggling.contains(space.space))
            }
            Menu(Wording.restart(l)) {
                ForEach(store.spaces.filter { $0.state != .off }) { space in
                    Button("\(space.state.marker) \(space.space)") { model.restart(space) }
                        .disabled(store.toggling.contains(space.space))
                }
            }
            .disabled(store.spaces.allSatisfy { $0.state == .off })
            // Only a space that is off can be started, with whatever agent.
            let startable = store.spaces.filter { $0.state == .off && !($0.starters ?? []).isEmpty }
            if store.spaces.contains(where: { !($0.starters ?? []).isEmpty }) {
                Menu(Wording.startWith(l)) {
                    ForEach(startable) { space in
                        Section(space.space) {
                            ForEach(space.starters ?? [], id: \.self) { name in
                                Button(name) { model.start(space, with: name) }
                                    .disabled(store.toggling.contains(space.space))
                            }
                        }
                    }
                }
                .disabled(startable.isEmpty)
            }
            let withActions = store.spaces.filter { !($0.actions ?? []).isEmpty }
            if !withActions.isEmpty {
                Menu(Wording.actions(l)) {
                    ForEach(withActions) { space in
                        Section(space.running.map { "\(space.space) · " + Wording.actionRunning($0) } ?? space.space) {
                            ForEach(space.actions ?? [], id: \.self) { name in
                                Button(name) { model.runAction(name, in: space) }
                                    .disabled(space.running != nil)
                            }
                        }
                    }
                }
            }
            Button(Wording.stopIdle(l) + " …") { model.stopIdle() }
                .disabled(SpaceStatus.idleNames(in: store.spaces).isEmpty)
        }
        Divider()
        Button(l.pick("Konfigurationsdatei öffnen", "Open configuration file")) { model.openConfigFile() }
        Button(l.pick("Einstellungen …", "Settings …")) {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Button(l.pick("Kelpie beenden", "Quit Kelpie")) { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
