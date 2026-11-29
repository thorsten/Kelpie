import KelpieKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.hcPath) private var hcPath = ""
    @AppStorage(SettingsKey.agentCommand) private var agentCommand = ""
    @AppStorage(SettingsKey.useSimulator) private var useSimulator = false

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
                Text("Gilt für Spaces ohne eigenen Eintrag in spaces.json. Leer bedeutet „\(SpacesConfig.builtInAgent)“.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Konfigurationsdatei öffnen") { model.openConfigFile() }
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
                Toggle("Auch den iPad-Simulator verbinden (127.0.0.1:\(String(DeckProtocol.port)))", isOn: $useSimulator)
                Text("Für die Entwicklung. Ein iPad am USB-Kabel hat Vorrang.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: hcPath) { model.hcPathChanged() }
    }
}
