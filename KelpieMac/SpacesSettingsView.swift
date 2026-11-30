import KelpieKit
import KelpieMacCore
import SwiftUI

/// Edits spaces.json: one entry per space plus the defaults. The file stays the place
/// where the configuration lives; this is a form on top of it.
struct SpacesSettingsView: View {
    let model: AppModel
    @AppStorage(SettingsKey.language) private var languageSetting = "system"
    private var l: Language { Language(setting: languageSetting) }
    @AppStorage(SettingsKey.agentCommand) private var agentCommand = ""
    @AppStorage(SettingsKey.notifyFinished) private var notifyFinished = false
    @State private var selection: String? = SpacesConfig.defaultsKey
    /// Counts saves, so the editor starts fresh from the file after each one.
    @State private var revision = 0

    private var fallbackAgent: String { agentCommand.isEmpty ? SpacesConfig.builtInAgent : agentCommand }

    var body: some View {
        switch Result(catching: { try model.configFile.current() }) {
        case let .failure(error):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text(l.pick(
                    "Die Konfigurationsdatei lässt sich nicht lesen und wird deshalb hier nicht verändert.",
                    "The configuration file cannot be read and is therefore not changed here."
                ))
                Text(error.localizedDescription).font(.callout).foregroundStyle(.secondary)
                Button(l.pick("Konfigurationsdatei öffnen", "Open configuration file")) { model.openConfigFile() }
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
                Label(l.pick("Vorgabe für alle", "Default for all"), systemImage: "square.stack.3d.up")
                    .tag(SpacesConfig.defaultsKey)
                Section("Spaces") {
                    ForEach(live, id: \.self) { name in
                        row(
                            name, configured: config.entries[name] != nil, hidden: config.isHidden(name),
                            pinned: config.isPinned(name)
                        )
                    }
                }
                if !stale.isEmpty {
                    Section(l.pick("Nicht aktiv", "Not active")) {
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
                    model: model, name: name, config: config, fallbackAgent: fallbackAgent,
                    fallbackNotifyFinished: notifyFinished, l: l,
                    save: { entry in
                        try model.configFile.setEntry(entry, for: name)
                        revision += 1
                        model.arrangementChanged()
                        model.applyShortcut()
                    },
                    openFile: { model.openConfigFile() }
                )
                .id("\(name)#\(revision)#\(l.rawValue)#\(notifyFinished)")
            } else {
                Text(l.pick("Space auswählen", "Select a space")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func row(_ name: String, configured: Bool, hidden: Bool, pinned: Bool = false) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(hidden ? .secondary : .primary)
            Spacer()
            if hidden {
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondary)
                    .help(l.pick("Ausgeblendet", "Hidden"))
            } else if pinned {
                Image(systemName: "pin")
                    .foregroundStyle(.secondary)
                    .help(l.pick("Angepinnt", "Pinned"))
            } else if configured {
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
                    .help(l.pick("Hat einen eigenen Eintrag", "Has an entry of its own"))
            }
        }
        .tag(name)
    }
}

/// One line of the actions' editor.
private struct ActionRow: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var run: String
    var tab: Bool
}

/// One line of the named agents' editor.
private struct AgentRow: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var run: String
}

private struct SpaceEntryEditor: View {
    enum AgentMode: Hashable {
        case inherit
        case custom
        case none
    }

    let model: AppModel
    let name: String
    let config: SpacesConfig
    let fallbackAgent: String
    let fallbackNotifyFinished: Bool
    let l: Language
    let save: (SpacesConfig.Entry) throws -> Void
    let openFile: () -> Void

    @State private var mode: AgentMode
    @State private var agent: String
    @State private var up: String
    @State private var down: String
    @State private var hidden: Bool
    /// "inherit", "yes" or "no".
    @State private var finished: String
    @State private var icon: String
    @State private var actions: [ActionRow]
    @State private var pinned: Bool
    /// The place as typed; empty for none.
    @State private var order: String
    @State private var shortcut: KeyShortcut?
    @State private var agents: [AgentRow]
    /// Hours of being idle after which the agents are stopped: -1 for what the default
    /// says, 0 for never.
    @State private var idleStop: Int
    @State private var problem: String?

    private let saved: SpacesConfig.Entry
    private var isDefaults: Bool { name == SpacesConfig.defaultsKey }

    init(
        model: AppModel, name: String, config: SpacesConfig, fallbackAgent: String,
        fallbackNotifyFinished: Bool, l: Language,
        save: @escaping (SpacesConfig.Entry) throws -> Void, openFile: @escaping () -> Void
    ) {
        self.fallbackNotifyFinished = fallbackNotifyFinished
        self.model = model
        self.l = l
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
        _finished = State(initialValue: entry.notifyFinished.map { $0 ? "yes" : "no" } ?? "inherit")
        _icon = State(initialValue: entry.icon ?? "")
        _pinned = State(initialValue: entry.pinned == true)
        _order = State(initialValue: entry.order.map(String.init) ?? "")
        _shortcut = State(initialValue: name == SpacesConfig.defaultsKey ? nil : entry.shortcut)
        _agents = State(initialValue: (entry.agents ?? []).map { AgentRow(name: $0.name, run: $0.run) })
        // The defaults have nothing to inherit from: unset is never there.
        _idleStop = State(initialValue: entry.stopIdleAfterHours ?? (name == SpacesConfig.defaultsKey ? 0 : -1))
        _actions = State(initialValue: (entry.actions ?? []).map { ActionRow(name: $0.name, run: $0.run, tab: $0.isTyped) })
    }

    /// The names of the defaults' named agents, which a space has as well.
    private var inheritedAgents: [String] {
        isDefaults ? [] : (config.entries[SpacesConfig.defaultsKey]?.normalized.agents ?? []).map(\.name)
    }

    /// The names of the defaults' actions, which a space has as well.
    private var inheritedActions: [String] {
        isDefaults ? [] : (config.entries[SpacesConfig.defaultsKey]?.normalized.actions ?? []).map(\.name)
    }

    /// Whether the entered name is a symbol this Mac can draw. The iPad decides for
    /// itself; the two systems know almost the same symbols.
    private var iconExists: Bool {
        let name = edited.icon ?? ""
        return SpacesConfig.isSymbolName(name) && NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    /// What already has the chosen shortcut: another space's name, or the menu.
    private var shortcutTakenBy: String? {
        guard let shortcut else { return nil }
        if model.menuShortcut?.isSameKeys(as: shortcut) == true {
            return l.pick("das Öffnen des Menüs", "opening the menu")
        }
        return config.space(using: shortcut, except: name)
    }

    private var orderText: String { order.trimmingCharacters(in: .whitespaces) }
    /// True when something other than a whole number stands in the field.
    private var orderInvalid: Bool { !orderText.isEmpty && Int(orderText) == nil }

    /// What the form would write.
    private var edited: SpacesConfig.Entry {
        let command: String?
        switch mode {
        case .inherit: command = nil
        case .none: command = SpacesConfig.noAgent
        case .custom: command = agent
        }
        return SpacesConfig.Entry(
            agent: command, up: up, down: down, hidden: hidden,
            notifyFinished: finished == "inherit" ? nil : finished == "yes",
            icon: isDefaults ? nil : icon,
            actions: actions.map { SpaceAction(name: $0.name, run: $0.run, tab: $0.tab ? true : nil) },
            pinned: isDefaults ? nil : pinned, order: isDefaults ? nil : Int(orderText),
            shortcut: isDefaults ? nil : shortcut,
            agents: agents.map { NamedAgent(name: $0.name, run: $0.run) },
            stopIdleAfterHours: idleStop < 0 || (isDefaults && idleStop == 0) ? nil : idleStop
        ).normalized
    }

    /// The limits on offer, with the saved one if it was written by hand.
    private var idleStopChoices: [Int] {
        var hours = [1, 2, 4, 8, 12, 24]
        if let own = saved.stopIdleAfterHours, own > 0, !hours.contains(own) { hours.append(own) }
        return hours.sorted()
    }

    private func hoursLabel(_ hours: Int) -> String {
        hours == 1 ? l.pick("nach 1 Stunde", "after 1 hour") : l.pick("nach \(hours) Stunden", "after \(hours) hours")
    }

    /// What the defaults say about stopping idle agents, in words.
    private var inheritedIdleStop: String {
        config.stopIdleAfterHours(for: SpacesConfig.defaultsKey).map(hoursLabel) ?? l.pick("nie", "never")
    }

    /// The command a space gets when it has none of its own.
    private var inheritedAgent: String {
        let defaults = config.entries[SpacesConfig.defaultsKey]?.normalized.agent
        let command = isDefaults ? fallbackAgent : defaults ?? fallbackAgent
        return command == SpacesConfig.noAgent ? l.pick("kein Agent", "no agent") : command
    }

    /// What applies to this entry while it does not decide itself.
    private var inheritedFinished: Bool {
        isDefaults
            ? fallbackNotifyFinished
            : config.notifiesWhenFinished(SpacesConfig.defaultsKey, fallback: fallbackNotifyFinished)
    }

    private var noCommand: String { l.pick("kein Befehl", "no command") }

    private func inheritedHook(_ hook: SpaceHook) -> String {
        guard !isDefaults else { return noCommand }
        return config.hook(hook, for: SpacesConfig.defaultsKey) ?? noCommand
    }

    private var customAgentMissing: Bool { mode == .custom && edited.agent == nil }

    var body: some View {
        Form {
            Section(isDefaults
                ? l.pick("Vorgabe für alle Spaces ohne eigenen Eintrag", "Default for all spaces without an entry of their own")
                : name
            ) {
                Picker("Agent", selection: $mode) {
                    Text(isDefaults
                        ? l.pick("Befehl aus „Allgemein“", "Command from “General”")
                        : l.pick("Vorgabe verwenden", "Use the default")).tag(AgentMode.inherit)
                    Text(l.pick("Eigener Befehl", "Own command")).tag(AgentMode.custom)
                    Text(l.pick("Kein Agent", "No agent")).tag(AgentMode.none)
                }
                .pickerStyle(.radioGroup)
                switch mode {
                case .inherit:
                    Text(l.pick("Zurzeit: \(inheritedAgent)", "Currently: \(inheritedAgent)"))
                        .font(.callout).foregroundStyle(.secondary)
                case .custom:
                    TextField(l.pick("Befehl", "Command"), text: $agent, prompt: Text(SpacesConfig.builtInAgent))
                        .font(.body.monospaced())
                    if customAgentMissing {
                        Text(l.pick("Bitte einen Befehl eintragen.", "Please enter a command."))
                            .font(.callout).foregroundStyle(.red)
                    }
                case .none:
                    Text(l.pick(
                        "Ein Tipp auf die Taste führt nur die Befehle unten aus.",
                        "A tap on the button only runs the commands below."
                    ))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach($agents) { $row in
                    HStack {
                        TextField(l.pick("Name", "Name"), text: $row.name, prompt: Text("Codex"))
                            .labelsHidden()
                            .frame(width: 120)
                        TextField(l.pick("Befehl", "Command"), text: $row.run, prompt: Text("sandbox run codex"))
                            .labelsHidden()
                            .font(.body.monospaced())
                        Button(l.pick("Agent entfernen", "Remove agent"), systemImage: "minus.circle") {
                            agents.removeAll { $0.id == row.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                Button(l.pick("Agent hinzufügen", "Add agent"), systemImage: "plus") {
                    agents.append(AgentRow(name: "", run: ""))
                }
                .disabled(agents.count >= NamedAgent.maxCount)
            } header: {
                Text(l.pick("Weitere Agents", "Further agents"))
            } footer: {
                Text(
                    l.pick(
                        "Agent-Befehle mit Namen, mit denen sich ein ausgeschalteter Space statt mit dem Agent oben starten lässt: im Menü unter „Starten mit“, auf dem iPad oder iPhone nach langem Druck auf die Taste. Ein Tipp oder Klick startet weiter den Agent oben, „Neu starten“ ebenso. Eine Zeile ohne Name oder Befehl wird nicht gesichert.",
                        "Agent commands with a name, to start a space that is off with instead of the agent above: in the menu under “Start with”, on the iPad or iPhone after a long press on the button. A tap or click still starts the agent above, and so does “Restart”. A line without a name or a command is not saved."
                    ) + (isDefaults
                        ? l.pick(" Die Agents der Vorgabe hat jeder Space.", " Every space has the default's agents.")
                        : inheritedAgents.isEmpty
                            ? ""
                            : l.pick(
                                " Aus der Vorgabe kommen dazu: \(inheritedAgents.joined(separator: ", ")). Ein eigener Agent gleichen Namens ersetzt ihn.",
                                " From the default come as well: \(inheritedAgents.joined(separator: ", ")). An own agent of the same name replaces it."
                            ))
                )
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                TextField(l.pick("Vor dem Start", "Before starting"), text: $up, prompt: Text(inheritedHook(.up)))
                    .font(.body.monospaced())
                TextField(l.pick("Nach dem Beenden", "After stopping"), text: $down, prompt: Text(inheritedHook(.down)))
                    .font(.body.monospaced())
            } footer: {
                Text(l.pick(
                    "Shell-Befehle, ausgeführt mit /bin/zsh -lc im Ordner des ersten Tabs. Leer heißt: \(isDefaults ? "kein Befehl" : "es gilt die Vorgabe").",
                    "Shell commands, run with /bin/zsh -lc in the folder of the first tab. Empty means: \(isDefaults ? "no command" : "the default applies")."
                ))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ForEach($actions) { $row in
                    HStack {
                        TextField(l.pick("Name", "Name"), text: $row.name, prompt: Text(l.pick("Tests", "Tests")))
                            .labelsHidden()
                            .frame(width: 120)
                        TextField(l.pick("Befehl", "Command"), text: $row.run, prompt: Text("make test"))
                            .labelsHidden()
                            .font(.body.monospaced())
                        Toggle(l.pick("im Tab", "in a tab"), isOn: $row.tab)
                            .toggleStyle(.checkbox)
                            .fixedSize()
                        Button(l.pick("Aktion entfernen", "Remove action"), systemImage: "minus.circle") {
                            actions.removeAll { $0.id == row.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                Button(l.pick("Aktion hinzufügen", "Add action"), systemImage: "plus") {
                    actions.append(ActionRow(name: "", run: "", tab: false))
                }
                .disabled(actions.count >= SpaceAction.maxCount)
            } header: {
                Text(Wording.actions(l))
            } footer: {
                Text(
                    l.pick(
                        "Benannte Shell-Befehle wie „Tests“ oder „Container neu starten“, ausgeführt wie die Befehle oben im Ordner des ersten Tabs. Sie stehen im Menü unter „Aktionen“ und auf dem iPad oder iPhone nach langem Druck auf die Taste. Das Gerät kennt und sendet nur den Namen. Eine Zeile ohne Name oder Befehl wird nicht gesichert. Mit „im Tab“ wird der Befehl stattdessen sichtbar in einen freien Shell-Tab des Space getippt; Kelpie erfährt dann nicht, wie er ausgeht.",
                        "Named shell commands such as “Tests” or “Restart containers”, run like the commands above in the folder of the first tab. They appear in the menu under “Actions” and on the iPad or iPhone after a long press on the button. The device knows and sends only the name. A line without a name or a command is not saved. With “in a tab” the command is typed visibly into a free shell tab of the space instead; Kelpie then does not learn how it ends."
                    ) + (isDefaults
                        ? l.pick(" Die Aktionen der Vorgabe hat jeder Space.", " Every space has the default's actions.")
                        : inheritedActions.isEmpty
                            ? ""
                            : l.pick(
                                " Aus der Vorgabe kommen dazu: \(inheritedActions.joined(separator: ", ")). Eine eigene Aktion gleichen Namens ersetzt sie.",
                                " From the default come as well: \(inheritedActions.joined(separator: ", ")). An own action of the same name replaces it."
                            ))
                )
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Picker(l.pick("Mitteilung, wenn der Agent fertig ist", "Notify when the agent is finished"), selection: $finished) {
                    Text(
                        (isDefaults ? l.pick("Wie in „Allgemein“", "As in “General”") : l.pick("Vorgabe verwenden", "Use the default"))
                            + l.pick(" (zurzeit \(inheritedFinished ? "ja" : "nein"))", " (currently \(inheritedFinished ? "yes" : "no"))")
                    ).tag("inherit")
                    Text(l.pick("Ja", "Yes")).tag("yes")
                    Text(l.pick("Nein", "No")).tag("no")
                }
            }
            Section {
                Picker(l.pick("Agent beenden, wenn er nur bereit ist", "Stop the agent when it is only ready"), selection: $idleStop) {
                    if !isDefaults {
                        Text(l.pick("Vorgabe verwenden (zurzeit \(inheritedIdleStop))", "Use the default (currently \(inheritedIdleStop))")).tag(-1)
                    }
                    Text(l.pick("nie", "never")).tag(0)
                    ForEach(idleStopChoices, id: \.self) { hours in
                        Text(hoursLabel(hours)).tag(hours)
                    }
                }
            } footer: {
                Text(l.pick(
                    "Ist der Space so lange bereit, ohne zu arbeiten, beendet Kelpie seine Agents wie nach einem Klick, samt dem Befehl „Nach dem Beenden“. Ein Agent, der arbeitet oder auf dich wartet, wird nie beendet. Kelpie prüft einmal pro Minute, solange die App läuft, und vermerkt das Beenden im Menü. Ausgeblendete Spaces bleiben unberührt.",
                    "When the space has been ready for that long without working, Kelpie stops its agents as after a click, including the command “After stopping”. An agent that works or waits for you is never stopped. Kelpie checks once a minute while the app runs, and notes the stop in the menu. Hidden spaces are left alone."
                ))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !isDefaults {
                Section {
                    HStack {
                        TextField("Symbol", text: $icon, prompt: Text(l.pick("z. B. shippingbox", "e.g. shippingbox")))
                            .font(.body.monospaced())
                        if iconExists, let name = edited.icon {
                            Image(systemName: name).font(.title3).frame(width: 28)
                        }
                    }
                    if edited.icon != nil, !iconExists {
                        Text(l.pick(
                            "Dieser Mac kennt kein SF Symbol mit diesem Namen.",
                            "This Mac knows no SF Symbol of that name."
                        ))
                            .font(.callout).foregroundStyle(.red)
                    }
                } footer: {
                    Text(l.pick(
                        "Der Name eines SF Symbols, etwa globe, book oder shippingbox. Es erscheint auf der Taste auf dem iPad oder iPhone, damit der Space auch an der Form zu erkennen ist.",
                        "The name of an SF Symbol, such as globe, book or shippingbox. It appears on the button on the iPad or iPhone, so the space can be told by its shape too."
                    ))
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section {
                    Toggle(l.pick("Vorn anpinnen", "Pin to the front"), isOn: $pinned)
                    TextField(l.pick("Platz", "Place"), text: $order, prompt: Text(l.pick("nach Name", "by name")))
                        .frame(maxWidth: 220)
                    if orderInvalid {
                        Text(l.pick("Bitte eine ganze Zahl eintragen oder das Feld leer lassen.", "Please enter a whole number or leave the field empty."))
                            .font(.callout).foregroundStyle(.red)
                    }
                } header: {
                    Text(l.pick("Reihenfolge", "Order"))
                } footer: {
                    Text(l.pick(
                        "Angepinnte Spaces stehen im Menü und auf dem iPad oder iPhone immer vorn und wandern nicht mit ihrem Zustand. Der Platz ist eine Zahl: kleinere zuerst, Spaces ohne Zahl folgen nach Name. Mit „Aktive Spaces zuerst“ gilt der Platz innerhalb eines Zustands.",
                        "Pinned spaces always come first in the menu and on the iPad or iPhone and do not move with their state. The place is a number: lower ones first, spaces without a number follow by name. With “Show active spaces first” the place counts within a state."
                    ))
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section {
                    ShortcutRecorder(
                        title: l.pick("Schalten mit", "Toggle with"), shortcut: $shortcut, model: model, l: l,
                        // What macOS said applies to the saved shortcut only.
                        refused: shortcut == saved.shortcut && model.refusedSpaceShortcuts.contains(name)
                    )
                    if let shortcutTakenBy {
                        Text(l.pick(
                            "Diesen Kurzbefehl hat schon \(shortcutTakenBy).",
                            "This shortcut already belongs to \(shortcutTakenBy)."
                        ))
                            .font(.callout).foregroundStyle(.red)
                    }
                } header: {
                    Text(l.pick("Kurzbefehl", "Shortcut"))
                } footer: {
                    Text(l.pick(
                        "Schaltet diesen Space aus jeder App, wie ein Klick im Menü: Ein ausgeschalteter Space startet, ein bereiter stoppt, und vor dem Stoppen eines Space, der arbeitet oder auf dich wartet, fragt Kelpie nach. Der Kurzbefehl braucht ⌃, ⌥ oder ⌘ und gilt nach dem Sichern. Solange der Space ausgeblendet ist, bewirkt er nichts.",
                        "Toggles this space from any app, like a click in the menu: a space that is off starts, a ready one stops, and before stopping a space that works or waits for you, Kelpie asks. The shortcut needs ⌃, ⌥ or ⌘ and applies once saved. While the space is hidden it does nothing."
                    ))
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section {
                    Toggle(l.pick("In Kelpie ausblenden", "Hide in Kelpie"), isOn: $hidden)
                } footer: {
                    Text(l.pick(
                        "Der Space erscheint dann weder im Menü noch auf dem iPad oder iPhone und löst keine Mitteilungen aus. In Herdr ändert sich nichts.",
                        "The space then appears neither in the menu nor on the iPad or iPhone and triggers no notifications. Nothing changes in Herdr."
                    ))
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section {
                HStack {
                    Button(l.pick("Konfigurationsdatei öffnen", "Open configuration file"), action: openFile)
                    Spacer()
                    if let problem {
                        Text(problem).font(.callout).foregroundStyle(.red).lineLimit(2)
                    }
                    Button(l.pick("Sichern", "Save")) {
                        do {
                            try save(edited)
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                    .keyboardShortcut("s")
                    .disabled(edited == saved || customAgentMissing || orderInvalid || shortcutTakenBy != nil)
                }
            }
        }
        .formStyle(.grouped)
    }
}
