import KelpieKit
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.hcPath) private var hcPath = ""
    @AppStorage(SettingsKey.agentCommand) private var agentCommand = ""
    @AppStorage(SettingsKey.useSimulator) private var useSimulator = false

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
