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
    /// Whether no notifications are posted between two times of the day, and the two
    /// times as minutes after midnight.
    static let quietHours = "quietHours"
    static let quietFrom = "quietFrom"
    static let quietUntil = "quietUntil"
    /// "de", "en" or "system".
    static let language = "language"
    /// The `hc` version whose "not checked" notice was dismissed in the menu.
    static let dismissedHcVersion = "dismissedHcVersion"
    /// The shortcut that opens the menu from any app, as `KeyShortcut.stored`; empty for none.
    static let globalShortcut = "globalShortcut"
    /// Whether Kelpie asks GitHub once a day for a newer version. Off unless switched on.
    static let checkForUpdates = "checkForUpdates"
    /// When GitHub was asked last, as seconds since 1970, and the version it named.
    static let lastUpdateCheck = "lastUpdateCheck"
    static let latestVersion = "latestVersion"
    /// The version whose "is available" notice was dismissed in the menu.
    static let dismissedUpdate = "dismissedUpdate"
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
    /// The one model of the app: the menu's, and the one the Shortcuts actions use
    /// when the system starts the app for them.
    static let shared = AppModel()

    let store: SpaceStore
    let link: DeckLink
    let notifier = Notifier()
    /// Tells the desktop widget what the menu shows.
    private let boardFeed = BoardFeed()
    /// Stops spaces that have been idle for longer than spaces.json allows.
    let idleStopper: IdleStopper
    let configFile = AppModel.makeConfigFile()

    /// The user's spaces.json; in the demo a file of its own with the demo's entries,
    /// so the demo neither shows nor changes what the user configured.
    private nonisolated static func makeConfigFile() -> SpacesConfigFile {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KELPIE_DEMO"] == "1" {
            let url = FileManager.default.temporaryDirectory.appending(
                path: "kelpie-demo-\(ProcessInfo.processInfo.processIdentifier)/spaces.json", directoryHint: .notDirectory
            )
            let file = SpacesConfigFile(url: url)
            for (name, entry) in Demo.config.entries {
                try? file.setEntry(entry, for: name)
            }
            return file
        }
        #endif
        return SpacesConfigFile()
    }
    /// True while `hc` has not been found; the menu says so.
    private(set) var hcNotFound = false
    /// What `hc --version` said last; nil while unknown.
    private(set) var hcVersion: String?
    private var dismissedHcVersion = UserDefaults.standard.string(forKey: SettingsKey.dismissedHcVersion)
    @ObservationIgnored private let hc: any HcClient
    /// How often the version is read again: `hc` may be updated while Kelpie runs.
    private static let versionCheckInterval: Duration = .seconds(30 * 60)

    /// True when macOS refused the shortcut from the settings, usually because another
    /// app holds it.
    private(set) var shortcutRefused = false
    /// The spaces whose own shortcut macOS refused.
    private(set) var refusedSpaceShortcuts: Set<String> = []
    /// The spaces' shortcuts as they were registered last.
    private var appliedSpaceShortcuts: [String: KeyShortcut] = [:]
    /// True while a shortcut is recorded in the settings and none may fire.
    private var shortcutsSuspended = false
    /// How often spaces.json is looked at for shortcuts changed by hand.
    private static let shortcutPoll: Duration = .seconds(5)

    /// The shortcut that opens the menu, as the settings hold it.
    var menuShortcut: KeyShortcut? {
        KeyShortcut(stored: UserDefaults.standard.string(forKey: SettingsKey.globalShortcut))
    }

    private var spaceShortcuts: [String: KeyShortcut] {
        #if DEBUG
        if demoClient != nil { return [:] }
        #endif
        return ((try? configFile.current()) ?? SpacesConfig()).shortcuts
    }

    /// Registers the shortcut that opens the menu and those of the spaces, in place of
    /// the ones registered before. Called at the start and whenever one changes.
    func applyShortcut() {
        shortcutsSuspended = false
        HotKey.shared.removeAll()
        shortcutRefused = false
        if let menuShortcut {
            shortcutRefused = !HotKey.shared.add(menuShortcut) { StatusItem.toggleMenu() }
        }
        let shortcuts = spaceShortcuts
        var refused: Set<String> = []
        // By name, so that of two spaces with the same keys always the same one wins.
        for name in shortcuts.keys.sorted() {
            guard let shortcut = shortcuts[name] else { continue }
            let added = HotKey.shared.add(shortcut) { [weak self] in self?.toggleByShortcut(name) }
            if !added { refused.insert(name) }
        }
        appliedSpaceShortcuts = shortcuts
        refusedSpaceShortcuts = refused
    }

    /// While a new shortcut is recorded, the old ones must not fire.
    func suspendShortcut() {
        shortcutsSuspended = true
        HotKey.shared.removeAll()
    }

    /// A space's own shortcut was pressed: the same as a click on it in the menu. A
    /// space that is hidden or gone is not toggled.
    private func toggleByShortcut(_ name: String) {
        // Not on top of a question that is still open.
        guard NSApp.modalWindow == nil,
              let space = store.spaces.first(where: { $0.space == name }),
              !store.toggling.contains(name)
        else { return }
        toggle(space)
    }

    /// spaces.json can be edited by hand; its shortcuts are picked up from there.
    private func watchSpaceShortcuts() {
        Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.shortcutPoll)
                if !shortcutsSuspended, spaceShortcuts != appliedSpaceShortcuts {
                    applyShortcut()
                }
            }
        }
    }

    /// The installed `hc` version if Kelpie was never checked against it.
    var uncheckedHcVersion: String? {
        guard let hcVersion, !HcVersion.isTested(hcVersion) else { return nil }
        return hcVersion
    }

    /// The same, until the notice for exactly that version was dismissed.
    var hcVersionNotice: String? {
        uncheckedHcVersion == dismissedHcVersion ? nil : uncheckedHcVersion
    }

    func dismissHcVersionNotice() {
        dismissedHcVersion = uncheckedHcVersion
        UserDefaults.standard.set(dismissedHcVersion, forKey: SettingsKey.dismissedHcVersion)
    }

    private func checkHcVersion() async {
        // No answer says nothing about the version; a missing hc is reported elsewhere.
        hcVersion = try? await hc.version()
    }

    private func watchHcVersion() {
        Task {
            while !Task.isCancelled {
                await checkHcVersion()
                try? await Task.sleep(for: Self.versionCheckInterval)
            }
        }
    }
    /// The latest released version as GitHub named it last; kept across starts.
    private(set) var latestVersion = UserDefaults.standard.string(forKey: SettingsKey.latestVersion)
    private var dismissedUpdate = UserDefaults.standard.string(forKey: SettingsKey.dismissedUpdate)
    /// When GitHub answered last, nil if never.
    private(set) var lastUpdateCheck: Date? = {
        let seconds = UserDefaults.standard.double(forKey: SettingsKey.lastUpdateCheck)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }()
    /// True when the last request got no usable answer.
    private(set) var updateCheckFailed = false
    private(set) var isCheckingForUpdates = false
    @ObservationIgnored private var releases: (any ReleaseSource)? = GitHubReleaseSource()
    /// How often the app looks whether a request is due; the request itself is daily.
    private static let updateCheckPoll: Duration = .seconds(60 * 60)

    static var installedVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private var checksForUpdates: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.checkForUpdates)
    }

    /// A released version newer than this app, while the check is switched on.
    var availableUpdate: String? {
        // The demo (no source) shows its invented version whatever the switch says.
        guard checksForUpdates || releases == nil, let latestVersion,
              UpdateCheck.isNewer(latestVersion, than: Self.installedVersion)
        else { return nil }
        return latestVersion
    }

    /// The same, until the notice for exactly that version was dismissed.
    var updateNotice: String? {
        availableUpdate == dismissedUpdate ? nil : availableUpdate
    }

    func dismissUpdateNotice() {
        dismissedUpdate = availableUpdate
        UserDefaults.standard.set(dismissedUpdate, forKey: SettingsKey.dismissedUpdate)
    }

    func openReleasePage(of version: String) {
        if let page = UpdateCheck.page(of: version) { NSWorkspace.shared.open(page) }
    }

    /// Asks GitHub now if the check is switched on and, unless forced by the button in
    /// the settings, the last request is a day old.
    func checkForUpdates(force: Bool = false) async {
        guard checksForUpdates, let releases, !isCheckingForUpdates,
              force || UpdateCheck.isDue(last: lastUpdateCheck, now: Date())
        else { return }
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }
        // A failed request counts as asked, so a broken network is not tried every hour.
        lastUpdateCheck = Date()
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: SettingsKey.lastUpdateCheck)
        guard let version = try? await releases.latestVersion() else {
            updateCheckFailed = true
            return
        }
        updateCheckFailed = false
        latestVersion = version
        UserDefaults.standard.set(version, forKey: SettingsKey.latestVersion)
    }

    private func watchUpdates() {
        Task {
            while !Task.isCancelled {
                await checkForUpdates()
                try? await Task.sleep(for: Self.updateCheckPoll)
            }
        }
    }

    #if DEBUG
    /// Set in demo mode (see Demo.swift): the invented spaces.
    private var demoClient: FakeHcClient?
    #endif

    init() {
        let configFile = configFile
        let path: @Sendable () -> String = { UserDefaults.standard.string(forKey: SettingsKey.hcPath) ?? "" }
        var hc: any HcClient = ProcessHcClient(path: path)
        var events: (any HcEventSource)? = ProcessHcEventSource(path: path)
        var transport: any DeckTransport = CombinedTransport(
            // Every device on USB; the simulator on this Mac as well when switched on in the settings.
            primary: UsbmuxTransport(), secondary: TCPDeckTransport(),
            useSecondary: { UserDefaults.standard.bool(forKey: SettingsKey.useSimulator) }
        )
        #if DEBUG
        let isDemo = Demo.isOn
        if isDemo {
            let client = Demo.makeClient()
            demoClient = client
            hc = client
            events = nil
            transport = Demo.Transport()
        }
        #else
        let isDemo = false
        #endif
        self.hc = hc
        let controller = SpaceController(
            hc: hc,
            hooks: Self.hookRunner(isDemo: isDemo),
            // The demo uses no configuration of the user's, so nothing is hidden.
            config: { isDemo ? Self.demoConfig : try configFile.current() },
            fallbackAgent: {
                let command = UserDefaults.standard.string(forKey: SettingsKey.agentCommand) ?? ""
                return command.isEmpty ? SpacesConfig.builtInAgent : command
            }
        )
        store = SpaceStore(
            controller: controller, eventSource: events,
            arrange: { spaces in
                // An unreadable spaces.json hides nothing; its problem is shown in the menu.
                let config = isDemo ? Self.demoConfig : (try? configFile.current()) ?? SpacesConfig()
                return SpaceStatus.arranged(
                    spaces, hidden: config.isHidden,
                    // On by default; a missing value must not read as off.
                    activeFirst: UserDefaults.standard.object(forKey: SettingsKey.activeFirst) as? Bool ?? true,
                    icon: config.icon(for:),
                    actions: { config.actions(for: $0).map(\.name) },
                    typed: { config.actions(for: $0).filter(\.isTyped).map(\.name) },
                    pinned: config.isPinned, order: config.order(for:),
                    starters: { config.namedAgents(for: $0).map(\.name) }
                )
            }
        )
        // An unreadable spaces.json stops nothing.
        idleStopper = IdleStopper(store: store, hours: { space in
            isDemo ? nil : (try? configFile.current())?.stopIdleAfterHours(for: space)
        })
        link = DeckLink(
            store: store, transport: transport,
            hostName: Host.current().localizedName ?? "Mac",
            language: { AppLanguage.current }
        )
        Task { await self.start() }
    }

    /// The demo runs no real hooks.
    private static func hookRunner(isDemo: Bool) -> any HookRunner {
        #if DEBUG
        if isDemo { return Demo.hooks }
        #endif
        return ShellHookRunner()
    }

    private nonisolated static var demoConfig: SpacesConfig {
        #if DEBUG
        return Demo.config
        #else
        return SpacesConfig()
        #endif
    }

    private func start() async {
        applyShortcut()
        #if DEBUG
        if let demoClient {
            await Demo.fill(demoClient)
            if let version = Demo.hcVersion { await demoClient.setReportedVersion(version) }
            watchHcVersion()
            // The demo never asks the network; it may pretend that a version is out.
            releases = nil
            latestVersion = Demo.update
            dismissedUpdate = nil
            store.start()
            link.start()
            if Demo.showsFailedHook {
                await Demo.failHook()
                await store.refresh()
                _ = await store.toggle(Demo.hookSpace, force: false)
            }
            Demo.showMenuIfAsked()
            return
        }
        #endif
        if (UserDefaults.standard.string(forKey: SettingsKey.hcPath) ?? "").isEmpty {
            if let found = await ProcessHcClient.locateHc() {
                UserDefaults.standard.set(found, forKey: SettingsKey.hcPath)
            } else {
                hcNotFound = true
            }
        }
        let configFile = configFile
        // An unreadable spaces.json leaves only the switch in the settings.
        notifier.watch(store, config: { (try? configFile.current()) ?? SpacesConfig() })
        watchHcVersion()
        watchUpdates()
        watchSpaceShortcuts()
        idleStopper.start()
        feedWidget()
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
        // A space may now ask for notifications for the first time.
        notifier.settingsChanged()
    }

    /// A button of the widget was pressed. The widget may show an older list than the
    /// menu, so the request says what was meant: "start" never stops a space, and
    /// "stop" never starts one. Apart from that it is a click in the menu, with the
    /// same question before a space that works or waits for you is stopped.
    private func handle(_ request: BoardRequest) {
        guard NSApp.modalWindow == nil,
              let space = store.spaces.first(where: { $0.space == request.space }),
              !store.toggling.contains(space.space),
              (request.action == .start) == (space.state == .off)
        else { return }
        toggle(space)
    }

    private var isDemo: Bool {
        #if DEBUG
        return demoClient != nil
        #else
        return false
        #endif
    }

    /// The widget follows every change of the list, and learns when the app quits.
    private func feedWidget() {
        let feed = boardFeed
        store.observe { spaces in feed.update(spaces) }
        feed.watchRequests { [weak self] request in self?.handle(request) }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.boardFeed.update(self.store.spaces, isRunning: false)
            }
        }
    }

    /// After the language was changed: a connected iPad follows.
    func languageChanged() {
        // Not in the demo: its invented spaces do not belong on the desktop.
        if store.hasLoaded, !isDemo { boardFeed.update(store.spaces) }
        link.languageChanged()
        notifier.languageChanged()
    }

    func hcPathChanged() {
        hcNotFound = false
        Task {
            await checkHcVersion()
            await store.refresh()
        }
    }

    /// A click in the menu: asks before stopping a busy space, shows errors as an alert.
    func toggle(_ space: SpaceStatus) {
        var force = false
        let language = AppLanguage.current
        if space.state.needsForce {
            let question = space.stopQuestion(language, canInterrupt: true)
            let alert = NSAlert()
            alert.messageText = question.title
            alert.informativeText = [space.hint(language), question.text].compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: Wording.stopAnyway(language))
            // Only for a working agent: one that waits for you would lose its question.
            let canInterrupt = space.state == .busy
            if canInterrupt { alert.addButton(withTitle: Wording.interruptOnly(language)) }
            alert.addButton(withTitle: Wording.cancel(language))
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                force = true
            case .alertSecondButtonReturn where canInterrupt:
                interrupt(space, language)
                return
            default:
                return
            }
        }
        Task {
            let outcome = await store.toggle(space.space, force: force)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = language.pick(
                    "\(space.space) wurde nicht geschaltet.", "\(space.space) was not toggled."
                )
                alert.informativeText = outcome.text(language)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    /// "Restart" in the menu: asks before a space that works or waits for you.
    func restart(_ space: SpaceStatus) {
        let language = AppLanguage.current
        var force = false
        if space.state.needsForce {
            let question = space.restartQuestion(language)
            let alert = NSAlert()
            alert.messageText = question.title
            alert.informativeText = [space.hint(language), question.text].compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: Wording.restartAnyway(language))
            alert.addButton(withTitle: Wording.cancel(language))
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            force = true
        }
        Task {
            let outcome = await store.restart(space.space, force: force)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = language.pick(
                    "\(space.space) wurde nicht neu gestartet.", "\(space.space) was not restarted."
                )
                alert.informativeText = outcome.text(language)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    /// An action picked in the menu. A failure is shown as an alert; its output stays
    /// in the menu.
    func runAction(_ name: String, in space: SpaceStatus) {
        let language = AppLanguage.current
        Task {
            let outcome = await store.runAction(name, in: space.space)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = space.space
                alert.informativeText = outcome.text(language)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    /// The shown spaces for a Shortcuts action, read anew: the app may just have been
    /// started for it, or the list may be a few seconds old.
    func spacesForIntents() async -> [SpaceStatus] {
        await store.refresh()
        return store.spaces
    }

    /// "Start with" in the menu: starts a space that is off with a named agent.
    func start(_ space: SpaceStatus, with name: String) {
        let language = AppLanguage.current
        Task {
            let outcome = await store.start(space.space, with: name)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = language.pick(
                    "\(space.space) wurde nicht gestartet.", "\(space.space) was not started."
                )
                alert.informativeText = outcome.text(language)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    /// "Stop all ready spaces" in the menu: asks with the names, then stops those.
    func stopIdle() {
        let language = AppLanguage.current
        let names = SpaceStatus.idleNames(in: store.spaces)
        guard !names.isEmpty else { return }
        let question = Wording.stopIdleQuestion(names, language)
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.text
        alert.addButton(withTitle: Wording.stop(language))
        alert.addButton(withTitle: Wording.cancel(language))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            let outcome = await store.stopIdle(names)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                // The text starts with what went wrong; the title says what was asked.
                alert.messageText = Wording.stopIdle(language)
                alert.informativeText = outcome.text(language)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    private func interrupt(_ space: SpaceStatus, _ language: Language) {
        Task {
            let outcome = await store.interrupt(space.space)
            if !outcome.ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = language.pick(
                    "\(space.space) wurde nicht unterbrochen.", "\(space.space) was not interrupted."
                )
                alert.informativeText = outcome.text(language)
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
