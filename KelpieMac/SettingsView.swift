import KelpieKit
import KelpieMacCore
import ServiceManagement
import SwiftUI

/// Version and copyright as built into the app's Info.plist.
enum AppInfo {
    static var line: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let copyright = info["NSHumanReadableCopyright"] as? String ?? ""
        // Written by Scripts/stamp-commit.sh; tells builds of the same version apart.
        let commit = (info["KelpieCommit"] as? String).map { " (\($0))" } ?? ""
        return "Kelpie \(version)\(commit) · \(copyright)"
    }
}

struct SettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.language) private var languageSetting = "system"
    private var l: Language { Language(setting: languageSetting) }

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label(l.pick("Allgemein", "General"), systemImage: "gearshape") }
            SpacesSettingsView(model: model)
                .tabItem { Label("Spaces", systemImage: "square.grid.3x3") }
        }
        .frame(width: 640, height: 470)
    }
}

struct GeneralSettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.language) private var languageSetting = "system"
    private var l: Language { Language(setting: languageSetting) }
    @AppStorage(SettingsKey.hcPath) private var hcPath = ""
    @AppStorage(SettingsKey.agentCommand) private var agentCommand = ""
    @AppStorage(SettingsKey.useSimulator) private var useSimulator = false
    @AppStorage(SettingsKey.notifyNeedsYou) private var notifyNeedsYou = true
    @AppStorage(SettingsKey.notifyFinished) private var notifyFinished = false
    @AppStorage(SettingsKey.activeFirst) private var activeFirst = true
    @AppStorage(SettingsKey.quietHours) private var quietHours = false
    @AppStorage(SettingsKey.checkForUpdates) private var checkForUpdates = false

    /// What the last look for a newer version found.
    private var updateState: (text: String, isNews: Bool) {
        if model.isCheckingForUpdates {
            return (l.pick("Suche …", "Checking …"), false)
        }
        if let version = model.availableUpdate {
            return (l.pick(
                "Kelpie \(version) ist verfügbar. Installiert ist \(AppModel.installedVersion).",
                "Kelpie \(version) is available. Installed is \(AppModel.installedVersion)."
            ), true)
        }
        guard let last = model.lastUpdateCheck else {
            return (l.pick("Noch nicht gesucht.", "Not checked yet."), false)
        }
        let when = last.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened)
                .locale(Locale(identifier: l.pick("de_DE", "en_US")))
        )
        if model.updateCheckFailed {
            return (l.pick(
                "Die Suche am \(when) hat keine Antwort bekommen.",
                "The check on \(when) got no answer."
            ), false)
        }
        return (l.pick(
            "Kelpie \(AppModel.installedVersion) ist aktuell (zuletzt gesucht: \(when)).",
            "Kelpie \(AppModel.installedVersion) is up to date (last checked: \(when))."
        ), false)
    }
    @AppStorage(SettingsKey.quietFrom) private var quietFrom = QuietHours.standard.from
    @AppStorage(SettingsKey.quietUntil) private var quietUntil = QuietHours.standard.until

    /// A time of the day for a picker, kept as minutes after midnight.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { QuietHours.date(minuteOfDay: minutes.wrappedValue) },
            set: { minutes.wrappedValue = QuietHours.minuteOfDay($0) }
        )
    }

    @AppStorage(SettingsKey.globalShortcut) private var storedShortcut = ""
    /// The key monitor while the next key press is taken as the new shortcut.
    @State private var recorder: Any?
    /// Set when the last recorded key press could not serve as a shortcut.
    @State private var shortcutNeedsModifier = false

    private func startRecording() {
        shortcutNeedsModifier = false
        model.suspendShortcut()
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // esc gives up; the shortcut that was there stays.
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            var modifiers: KeyShortcut.Modifiers = []
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            guard let key = KeyShortcut.keyLabel(
                keyCode: Int(event.keyCode), characters: event.charactersIgnoringModifiers
            ) else { return nil }
            let shortcut = KeyShortcut(keyCode: Int(event.keyCode), modifiers: modifiers, key: key)
            if shortcut.isUsable {
                storedShortcut = shortcut.stored
                stopRecording()
            } else {
                shortcutNeedsModifier = true
            }
            return nil
        }
    }

    private func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        model.applyShortcut()
    }

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
        // Show what the system actually did, not what was asked for.
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private var hcProblem: String? {
        if hcPath.isEmpty { return l.pick("Kein Pfad eingetragen.", "No path entered.") }
        if !FileManager.default.isExecutableFile(atPath: hcPath) {
            return l.pick("Dort liegt kein ausführbares Programm.", "There is no executable at that path.")
        }
        return nil
    }

    var body: some View {
        Form {
            Section {
                Picker(l.pick("Sprache", "Language"), selection: $languageSetting) {
                    Text(l.pick("Wie das System", "Same as the system")).tag("system")
                    Text("Deutsch").tag("de")
                    Text("English").tag("en")
                }
                Text(l.pick(
                    "Gilt auch für das iPad, sobald es verbunden ist.",
                    "Also applies to the iPad once it is connected."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .onChange(of: languageSetting) { model.languageChanged() }
            Section {
                TextField(l.pick("Pfad zu hc", "Path to hc"), text: $hcPath, prompt: Text("/Users/…/.local/bin/hc"))
                    .onSubmit { model.hcPathChanged() }
                if let hcProblem {
                    Text(hcProblem).font(.callout).foregroundStyle(.red)
                } else if let version = model.hcVersion {
                    if model.uncheckedHcVersion == nil {
                        Text(l.pick("Gefunden: hc \(version)", "Found: hc \(version)"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(l.pick(
                            "Gefunden: hc \(version). Kelpie wurde mit hc \(HcVersion.testedList) geprüft, nicht mit dieser Version.",
                            "Found: hc \(version). Kelpie was checked with hc \(HcVersion.testedList), not with this version."
                        ))
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
            }
            Section {
                TextField(l.pick("Agent-Befehl", "Agent command"), text: $agentCommand, prompt: Text(SpacesConfig.builtInAgent))
                Text(l.pick(
                    "Gilt, wenn weder der Space noch die Vorgabe unter „Spaces“ einen Befehl festlegt. Leer bedeutet „\(SpacesConfig.builtInAgent)“.",
                    "Applies when neither the space nor the default under “Spaces” sets a command. Empty means “\(SpacesConfig.builtInAgent)”."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle(l.pick("Bei der Anmeldung starten", "Launch at login"), isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if SMAppService.mainApp.status == .requiresApproval {
                    Text(l.pick(
                        "Bitte in den Systemeinstellungen unter Allgemein → Anmeldeobjekte erlauben.",
                        "Please allow it in System Settings under General → Login Items."
                    ))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let loginProblem {
                    Text(loginProblem).font(.callout).foregroundStyle(.red)
                }
            }
            Section {
                LabeledContent(l.pick("Menü öffnen mit", "Open the menu with")) {
                    HStack {
                        if recorder != nil {
                            Text(l.pick("Tastenkombination drücken …", "Press the keys …"))
                                .foregroundStyle(.secondary)
                            Button(Wording.cancel(l)) { stopRecording() }
                        } else {
                            Text(KeyShortcut(stored: storedShortcut)?.display ?? l.pick("kein Kurzbefehl", "no shortcut"))
                                .monospaced()
                            Button(l.pick("Aufnehmen …", "Record …")) { startRecording() }
                            if !storedShortcut.isEmpty {
                                Button(l.pick("Entfernen", "Remove")) {
                                    storedShortcut = ""
                                    model.applyShortcut()
                                }
                            }
                        }
                    }
                }
                Text(l.pick(
                    "Öffnet das Kelpie-Menü aus jeder App; die Spaces lassen sich dann mit den Pfeiltasten wählen. Der Kurzbefehl braucht ⌃, ⌥ oder ⌘.",
                    "Opens the Kelpie menu from any app; the spaces can then be chosen with the arrow keys. The shortcut needs ⌃, ⌥ or ⌘."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if shortcutNeedsModifier {
                    Text(l.pick(
                        "Diese Taste allein geht nicht: bitte mit ⌃, ⌥ oder ⌘ drücken.",
                        "This key alone will not do: please press it with ⌃, ⌥ or ⌘."
                    ))
                        .font(.callout).foregroundStyle(.red)
                } else if model.shortcutRefused, recorder == nil {
                    Text(l.pick(
                        "macOS hat diesen Kurzbefehl abgelehnt; vermutlich nutzt ihn schon eine andere App.",
                        "macOS refused this shortcut; another app probably uses it already."
                    ))
                        .font(.callout).foregroundStyle(.red)
                }
            }
            .onDisappear { if recorder != nil { stopRecording() } }
            Section {
                Toggle(l.pick("Aktive Spaces zuerst anzeigen", "Show active spaces first"), isOn: $activeFirst)
                Text(l.pick(
                    "Im Menü und auf dem iPad: erst was dich braucht, dann was arbeitet, dann was bereit ist. Ausgeschaltete Spaces stehen darunter. Einzelne Spaces lassen sich unter „Spaces“ ausblenden.",
                    "In the menu and on the iPad: first what needs you, then what is working, then what is ready. Spaces that are off come below. Individual spaces can be hidden under “Spaces”."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .onChange(of: activeFirst) { model.arrangementChanged() }
            Section(l.pick("Mitteilungen", "Notifications")) {
                Toggle(l.pick(
                    "Wenn ein Space auf dich wartet oder einen Fehler meldet",
                    "When a space is waiting for you or reports an error"
                ), isOn: $notifyNeedsYou)
                Toggle(l.pick("Wenn ein Agent fertig ist", "When an agent is finished"), isOn: $notifyFinished)
                Text(l.pick(
                    "Für einzelne Spaces lässt sich „fertig“ unter „Spaces“ abweichend einstellen.",
                    "For individual spaces, “finished” can be set differently under “Spaces”."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle(l.pick("Ruhezeit: keine Mitteilungen", "Quiet hours: no notifications"), isOn: $quietHours)
                if quietHours {
                    HStack {
                        DatePicker(l.pick("von", "from"), selection: time($quietFrom), displayedComponents: .hourAndMinute)
                        DatePicker(l.pick("bis", "until"), selection: time($quietUntil), displayedComponents: .hourAndMinute)
                    }
                    .environment(\.locale, Locale(identifier: l.pick("de_DE", "en_US")))
                    Text(quietFrom == quietUntil
                        ? l.pick(
                            "Beginn und Ende sind gleich: Es gibt keine Ruhezeit.",
                            "Start and end are the same: there are no quiet hours."
                        )
                        : l.pick(
                            "Jeden Tag in dieser Zeit zeigt der Mac keine Mitteilungen, und sie werden nicht nachgeholt. Das Symbol in der Menüleiste und das iPad zeigen den Stand weiter.",
                            "Every day during this time the Mac shows no notifications, and they are not shown later. The menu bar icon and the iPad keep showing how things stand."
                        ))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let problem = model.notifier.problem(l), notifyNeedsYou || notifyFinished {
                    Text(problem).font(.callout).foregroundStyle(.red)
                }
            }
            .onChange(of: notifyNeedsYou) { model.notifier.settingsChanged() }
            .onChange(of: notifyFinished) { model.notifier.settingsChanged() }
            Section {
                Toggle(l.pick(
                    "Auch den iPad-Simulator verbinden (127.0.0.1:\(String(DeckProtocol.port)))",
                    "Also connect to the iPad simulator (127.0.0.1:\(String(DeckProtocol.port)))"
                ), isOn: $useSimulator)
                Text(l.pick(
                    "Für die Entwicklung. Ein iPad am USB-Kabel hat Vorrang.",
                    "For development. An iPad on the USB cable takes precedence."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle(l.pick("Nach neuen Versionen suchen", "Check for new versions"), isOn: $checkForUpdates)
                Text(l.pick(
                    "Fragt höchstens einmal am Tag bei GitHub nach der neuesten Version von Kelpie und zeigt im Menü einen Hinweis. Es wird nichts geladen oder installiert, und die Anfrage enthält nichts über dich oder diesen Mac.",
                    "Asks GitHub at most once a day for the latest version of Kelpie and shows a note in the menu. Nothing is downloaded or installed, and the request contains nothing about you or this Mac."
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if checkForUpdates {
                    HStack {
                        Text(updateState.text)
                            .font(.callout)
                            .foregroundStyle(updateState.isNews ? .primary : .secondary)
                        Spacer()
                        if let version = model.availableUpdate {
                            Button(l.pick("Seite öffnen", "Open page")) { model.openReleasePage(of: version) }
                        }
                        Button(l.pick("Jetzt suchen", "Check now")) {
                            Task { await model.checkForUpdates(force: true) }
                        }
                        .disabled(model.isCheckingForUpdates)
                    }
                }
            }
            .onChange(of: checkForUpdates) { Task { await model.checkForUpdates() } }
            Section {
                Text(AppInfo.line)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .formStyle(.grouped)
        .onChange(of: hcPath) { model.hcPathChanged() }
    }
}
