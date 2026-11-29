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
