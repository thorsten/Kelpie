import KelpieKit
import KelpieMacCore
import SwiftUI

/// Edits spaces.json: one entry per space plus the defaults. The file stays the place
/// where the configuration lives; this is a form on top of it.
struct SpacesSettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.agentCommand) private var agentCommand = ""
    @State private var selection: String? = SpacesConfig.defaultsKey
    /// Counts saves, so the editor starts fresh from the file after each one.
    @State private var revision = 0

    private var fallbackAgent: String { agentCommand.isEmpty ? SpacesConfig.builtInAgent : agentCommand }

    var body: some View {
        switch Result(catching: { try model.configFile.current() }) {
        case let .failure(error):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text("Die Konfigurationsdatei lässt sich nicht lesen und wird deshalb hier nicht verändert.")
                Text(error.localizedDescription).font(.callout).foregroundStyle(.secondary)
                Button("Konfigurationsdatei öffnen") { model.openConfigFile() }
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .success(config):
            content(config)
        }
    }

    private func content(_ config: SpacesConfig) -> some View {
        let live = model.store.allSpaceNames
        let stale = config.configuredSpaces.filter { !live.contains($0) }
        return HStack(spacing: 0) {
            List(selection: $selection) {
                Label("Vorgabe für alle", systemImage: "square.stack.3d.up")
                    .tag(SpacesConfig.defaultsKey)
                Section("Spaces") {
                    ForEach(live, id: \.self) { name in
                        row(name, configured: config.entries[name] != nil, hidden: config.isHidden(name))
                    }
                }
                if !stale.isEmpty {
                    Section("Nicht aktiv") {
                        ForEach(stale, id: \.self) { name in
                            row(name, configured: true, hidden: config.isHidden(name)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(width: 220)
            Divider()
            if let name = selection {
                SpaceEntryEditor(
                    name: name, config: config, fallbackAgent: fallbackAgent,
                    save: { entry in
                        try model.configFile.setEntry(entry, for: name)
                        revision += 1
                        model.arrangementChanged()
                    },
                    openFile: { model.openConfigFile() }
                )
                .id("\(name)#\(revision)")
            } else {
                Text("Space auswählen").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func row(_ name: String, configured: Bool, hidden: Bool) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(hidden ? .secondary : .primary)
            Spacer()
            if hidden {
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondary)
                    .help("Ausgeblendet")
            } else if configured {
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
                    .help("Hat einen eigenen Eintrag")
            }
        }
        .tag(name)
    }
}

private struct SpaceEntryEditor: View {
    enum AgentMode: Hashable {
        case inherit
        case custom
        case none
    }

    let name: String
    let config: SpacesConfig
    let fallbackAgent: String
    let save: (SpacesConfig.Entry) throws -> Void
    let openFile: () -> Void

    @State private var mode: AgentMode
    @State private var agent: String
    @State private var up: String
    @State private var down: String
    @State private var hidden: Bool
    @State private var problem: String?

    private let saved: SpacesConfig.Entry
    private var isDefaults: Bool { name == SpacesConfig.defaultsKey }

    init(
        name: String, config: SpacesConfig, fallbackAgent: String,
        save: @escaping (SpacesConfig.Entry) throws -> Void, openFile: @escaping () -> Void
    ) {
        self.name = name
        self.config = config
        self.fallbackAgent = fallbackAgent
        self.save = save
        self.openFile = openFile
        let entry = (config.entries[name] ?? SpacesConfig.Entry()).normalized
        saved = entry
        switch entry.agent {
        case nil: _mode = State(initialValue: .inherit)
        case SpacesConfig.noAgent: _mode = State(initialValue: AgentMode.none)
        default: _mode = State(initialValue: .custom)
        }
        _agent = State(initialValue: entry.agent == SpacesConfig.noAgent ? "" : entry.agent ?? "")
        _up = State(initialValue: entry.up ?? "")
        _down = State(initialValue: entry.down ?? "")
        _hidden = State(initialValue: entry.hidden == true)
    }

    /// What the form would write.
    private var edited: SpacesConfig.Entry {
        let command: String?
        switch mode {
        case .inherit: command = nil
        case .none: command = SpacesConfig.noAgent
        case .custom: command = agent
        }
        return SpacesConfig.Entry(agent: command, up: up, down: down, hidden: hidden).normalized
    }

    /// The command a space gets when it has none of its own.
    private var inheritedAgent: String {
        let defaults = config.entries[SpacesConfig.defaultsKey]?.normalized.agent
        let command = isDefaults ? fallbackAgent : defaults ?? fallbackAgent
        return command == SpacesConfig.noAgent ? "kein Agent" : command
    }

    private func inheritedHook(_ hook: SpaceHook) -> String {
        guard !isDefaults else { return "kein Befehl" }
        return config.hook(hook, for: SpacesConfig.defaultsKey) ?? "kein Befehl"
    }

    private var customAgentMissing: Bool { mode == .custom && edited.agent == nil }

    var body: some View {
        Form {
            Section(isDefaults ? "Vorgabe für alle Spaces ohne eigenen Eintrag" : name) {
                Picker("Agent", selection: $mode) {
                    Text(isDefaults ? "Befehl aus „Allgemein“" : "Vorgabe verwenden").tag(AgentMode.inherit)
                    Text("Eigener Befehl").tag(AgentMode.custom)
                    Text("Kein Agent").tag(AgentMode.none)
                }
                .pickerStyle(.radioGroup)
                switch mode {
                case .inherit:
                    Text("Zurzeit: \(inheritedAgent)").font(.callout).foregroundStyle(.secondary)
                case .custom:
                    TextField("Befehl", text: $agent, prompt: Text(SpacesConfig.builtInAgent))
                        .font(.body.monospaced())
                    if customAgentMissing {
                        Text("Bitte einen Befehl eintragen.").font(.callout).foregroundStyle(.red)
                    }
                case .none:
                    Text("Ein Tipp auf die Taste führt nur die Befehle unten aus.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("Vor dem Start", text: $up, prompt: Text(inheritedHook(.up)))
                    .font(.body.monospaced())
                TextField("Nach dem Beenden", text: $down, prompt: Text(inheritedHook(.down)))
                    .font(.body.monospaced())
            } footer: {
                Text("Shell-Befehle, ausgeführt mit /bin/zsh -lc im Ordner des ersten Tabs. Leer heißt: \(isDefaults ? "kein Befehl" : "es gilt die Vorgabe").")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !isDefaults {
                Section {
                    Toggle("In Kelpie ausblenden", isOn: $hidden)
                } footer: {
                    Text("Der Space erscheint dann weder im Menü noch auf dem iPad und löst keine Mitteilungen aus. In Herdr ändert sich nichts.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section {
                HStack {
                    Button("Konfigurationsdatei öffnen", action: openFile)
                    Spacer()
                    if let problem {
                        Text(problem).font(.callout).foregroundStyle(.red).lineLimit(2)
                    }
                    Button("Sichern") {
                        do {
                            try save(edited)
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                    .keyboardShortcut("s")
                    .disabled(edited == saved || customAgentMissing)
                }
            }
        }
        .formStyle(.grouped)
    }
}
