import AppKit
import Foundation
import KelpieKit
import KelpieMacCore
import Observation

/// Settings stored in UserDefaults. The keys are read from background code too,
/// which is why they are plain strings on a thread-safe store.
enum SettingsKey {
    static let hcPath = "hcPath"
    static let agentCommand = "agentCommand"
    static let useSimulator = "useSimulator"
    static let notifyNeedsYou = "notifyNeedsYou"
    static let notifyFinished = "notifyFinished"
    static let activeFirst = "activeFirst"
    /// "de", "en" or "system".
    static let language = "language"
}

/// The language chosen in the settings, for code outside of views.
enum AppLanguage {
    static var current: Language {
        Language(setting: UserDefaults.standard.string(forKey: SettingsKey.language))
    }
}

@MainActor
@Observable
final class AppModel {
    let store: SpaceStore
    let link: DeckLink
    let notifier = Notifier()
    let configFile = SpacesConfigFile()
    /// True while `hc` has not been found; the menu says so.
    private(set) var hcNotFound = false

    init() {
        let configFile = configFile
        let path: @Sendable () -> String = { UserDefaults.standard.string(forKey: SettingsKey.hcPath) ?? "" }
        let controller = SpaceController(
            hc: ProcessHcClient(path: path),
            hooks: ShellHookRunner(),
            config: { try configFile.current() },
            fallbackAgent: {
                let command = UserDefaults.standard.string(forKey: SettingsKey.agentCommand) ?? ""
                return command.isEmpty ? SpacesConfig.builtInAgent : command
            }
        )
        store = SpaceStore(
            controller: controller, eventSource: ProcessHcEventSource(path: path),
            arrange: { spaces in
                // An unreadable spaces.json hides nothing; its problem is shown in the menu.
                let config = (try? configFile.current()) ?? SpacesConfig()
                return SpaceStatus.arranged(
                    spaces, hidden: config.isHidden,
                    // On by default; a missing value must not read as off.
                    activeFirst: UserDefaults.standard.object(forKey: SettingsKey.activeFirst) as? Bool ?? true
                )
            }
        )
        // USB first; the iPad simulator on this Mac only when switched on in the settings.
        let transport = FallbackTransport(
            primary: UsbmuxTransport(), secondary: TCPDeckTransport(),
            useSecondary: { UserDefaults.standard.bool(forKey: SettingsKey.useSimulator) }
        )
        link = DeckLink(
            store: store, transport: transport,
            hostName: Host.current().localizedName ?? "Mac",
            language: { AppLanguage.current }
        )
        Task { await self.start() }
    }

    private func start() async {
        if (UserDefaults.standard.string(forKey: SettingsKey.hcPath) ?? "").isEmpty {
            if let found = await ProcessHcClient.locateHc() {
                UserDefaults.standard.set(found, forKey: SettingsKey.hcPath)
            } else {
                hcNotFound = true
            }
        }
        notifier.watch(store)
        store.start()
        link.start()
        #if DEBUG
        // For looking at the settings window without clicking through the menu:
        // KELPIE_OPEN_SETTINGS=1 open -a Kelpie
        if ProcessInfo.processInfo.environment["KELPIE_OPEN_SETTINGS"] == "1" {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        #endif
    }

    /// After a change to what is shown: apply it now instead of with the next poll.
    func arrangementChanged() {
        Task { await store.refresh() }
    }

    /// After the language was changed: a connected iPad follows.
    func languageChanged() {
        link.languageChanged()
    }

    func hcPathChanged() {
        hcNotFound = false
        Task { await store.refresh() }
    }

    /// A click in the menu: asks before stopping a busy space, shows errors as an alert.
    func toggle(_ space: SpaceStatus) {
        var force = false
        let language = AppLanguage.current
        if space.state.needsForce {
            let question = space.stopQuestion(language)
            let alert = NSAlert()
            alert.messageText = question.title
            alert.informativeText = [space.hint(language), question.text].compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: Wording.stopAnyway(language))
            alert.addButton(withTitle: Wording.cancel(language))
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            force = true
        }
        Task {
            let outcome = await store.toggle(space.space, force: force)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = language.pick(
                    "\(space.space) wurde nicht geschaltet.", "\(space.space) was not toggled."
                )
                alert.informativeText = outcome.message
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    /// Opens spaces.json in the default editor, creating a starting point if it is missing.
    func openConfigFile() {
        let url = configFile.url
        if !FileManager.default.fileExists(atPath: url.path) {
            let template = """
            {
              "defaults": { "agent": "\(SpacesConfig.builtInAgent)" }
            }

            """
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(template.utf8).write(to: url)
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
                return
            }
        }
        NSWorkspace.shared.open(url)
    }
}
