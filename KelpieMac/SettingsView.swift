import KelpieKit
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

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label("Allgemein", systemImage: "gearshape") }
            SpacesSettingsView(model: model)
                .tabItem { Label("Spaces", systemImage: "square.grid.3x3") }
        }
        .frame(width: 640, height: 430)
    }
}

struct GeneralSettingsView: View {
    let model: AppModel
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
        if hcPath.isEmpty { return "Kein Pfad eingetragen." }
        if !FileManager.default.isExecutableFile(atPath: hcPath) { return "Dort liegt kein ausführbares Programm." }
        return nil
    }

    var body: some View {
        Form {
            Section {
                TextField("Pfad zu hc", text: $hcPath, prompt: Text("/Users/…/.local/bin/hc"))
                    .onSubmit { model.hcPathChanged() }
                if let hcProblem {
                    Text(hcProblem).font(.callout).foregroundStyle(.red)
                }
            }
            Section {
                TextField("Agent-Befehl", text: $agentCommand, prompt: Text(SpacesConfig.builtInAgent))
                Text("Gilt, wenn weder der Space noch die Vorgabe unter „Spaces“ einen Befehl festlegt. Leer bedeutet „\(SpacesConfig.builtInAgent)“.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Bei der Anmeldung starten", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if SMAppService.mainApp.status == .requiresApproval {
                    Text("Bitte in den Systemeinstellungen unter Allgemein → Anmeldeobjekte erlauben.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let loginProblem {
                    Text(loginProblem).font(.callout).foregroundStyle(.red)
                }
            }
            Section {
                Toggle("Aktive Spaces zuerst anzeigen", isOn: $activeFirst)
                Text("Im Menü und auf dem iPad: erst was dich braucht, dann was arbeitet, dann was bereit ist. Ausgeschaltete Spaces stehen darunter. Einzelne Spaces lassen sich unter „Spaces“ ausblenden.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .onChange(of: activeFirst) { model.arrangementChanged() }
            Section("Mitteilungen") {
                Toggle("Wenn ein Space auf dich wartet oder einen Fehler meldet", isOn: $notifyNeedsYou)
                Toggle("Wenn ein Agent fertig ist", isOn: $notifyFinished)
                if let problem = model.notifier.problem, notifyNeedsYou || notifyFinished {
                    Text(problem).font(.callout).foregroundStyle(.red)
                }
            }
            .onChange(of: notifyNeedsYou) { model.notifier.settingsChanged() }
            .onChange(of: notifyFinished) { model.notifier.settingsChanged() }
            Section {
                Toggle("Auch den iPad-Simulator verbinden (127.0.0.1:\(String(DeckProtocol.port)))", isOn: $useSimulator)
                Text("Für die Entwicklung. Ein iPad am USB-Kabel hat Vorrang.")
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
