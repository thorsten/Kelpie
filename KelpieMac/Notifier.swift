import Foundation
import KelpieKit
import KelpieMacCore
import Observation
import UserNotifications

/// Posts a macOS notification when a space starts to need the user or its agent
/// finishes. Which of the two is wanted comes from the settings.
@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// True when macOS does not let Kelpie show notifications.
    private(set) var isDenied = false
    /// Why asking for permission failed, in the system's words.
    private(set) var errorText: String?

    /// Why notifications cannot be shown, nil while they can.
    func problem(_ language: Language) -> String? {
        if isDenied {
            return language.pick(
                "Mitteilungen sind für Kelpie in den Systemeinstellungen ausgeschaltet.",
                "Notifications for Kelpie are turned off in System Settings."
            )
        }
        return errorText
    }
    /// The two kinds of notification, each with its button to stop the space.
    private enum Category {
        static let needsYou = "needsYou"
        static let finished = "finished"
        static let stopAction = "stop"
        /// Key in `userInfo` for the name of the space.
        static let space = "space"
    }

    @ObservationIgnored private weak var store: SpaceStore?
    @ObservationIgnored private var previous: [SpaceStatus] = []
    /// spaces.json, for the spaces that decide about "finished" themselves.
    @ObservationIgnored private var config: () -> SpacesConfig = { SpacesConfig() }

    private var wantsNeedsYou: Bool {
        // On by default; `bool(forKey:)` alone would read a missing value as off.
        UserDefaults.standard.object(forKey: SettingsKey.notifyNeedsYou) as? Bool ?? true
    }

    /// The switch in the settings: what applies to a space that does not say itself.
    private var wantsFinished: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.notifyFinished)
    }

    /// The quiet hours from the settings, nil while they are switched off.
    static var quietHours: QuietHours? {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: SettingsKey.quietHours) else { return nil }
        return QuietHours(
            from: defaults.object(forKey: SettingsKey.quietFrom) as? Int ?? QuietHours.standard.from,
            until: defaults.object(forKey: SettingsKey.quietUntil) as? Int ?? QuietHours.standard.until
        )
    }

    func watch(_ store: SpaceStore, config: @escaping () -> SpacesConfig) {
        self.config = config
        self.store = store
        UNUserNotificationCenter.current().delegate = self
        languageChanged()
        store.observe { [weak self] spaces in self?.spacesChanged(spaces) }
        settingsChanged()
    }

    /// Asks macOS for permission once one of the switches is on.
    func settingsChanged() {
        guard wantsNeedsYou || wantsFinished || config().anyEntryNotifiesWhenFinished else {
            isDenied = false
            errorText = nil
            return
        }
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                isDenied = !granted
                errorText = nil
            } catch {
                isDenied = false
                errorText = error.localizedDescription
            }
        }
    }

    /// Registers the buttons under the notifications, in the chosen language.
    func languageChanged() {
        let l = AppLanguage.current
        func category(_ identifier: String, _ title: String) -> UNNotificationCategory {
            let stop = UNNotificationAction(identifier: Category.stopAction, title: title, options: [.destructive])
            return UNNotificationCategory(identifier: identifier, actions: [stop], intentIdentifiers: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories([
            category(Category.needsYou, l.pick("Agent beenden", "Stop agent")),
            category(Category.finished, l.pick("Beenden", "Stop")),
        ])
    }

    /// The button under a notification was pressed. It stops the space and never starts
    /// it. An agent is interrupted for it only where the notification was about one
    /// that waits for you and it still does; an agent that works again is left alone.
    private func stop(_ space: String, category: String) {
        guard let store else { return }
        Task {
            let outcome = await store.stop(space, interrupting: category == Category.needsYou ? [.blocked] : [])
            guard !outcome.ok else { return }
            let l = AppLanguage.current
            let content = UNMutableNotificationContent()
            content.title = l.pick("\(space) wurde nicht beendet", "\(space) was not stopped")
            content.body = outcome.text(l)
            content.sound = .default
            let request = UNNotificationRequest(identifier: "space." + space, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    private func spacesChanged(_ spaces: [SpaceStatus]) {
        let events = SpaceEvent.events(from: previous, to: spaces)
        previous = spaces
        // What happens in the quiet hours is not posted later either: by then the menu
        // bar icon and the iPad say how things stand.
        if Self.quietHours?.contains(Date()) == true { return }
        for event in events {
            switch event.kind {
            case .needsYou: guard wantsNeedsYou else { continue }
            case .finished:
                guard config().notifiesWhenFinished(event.space.space, fallback: wantsFinished) else { continue }
            }
            let content = UNMutableNotificationContent()
            let notice = event.notice(AppLanguage.current)
            content.title = notice.title
            content.body = notice.text
            content.sound = .default
            content.categoryIdentifier = event.kind == .needsYou ? Category.needsYou : Category.finished
            content.userInfo = [Category.space: event.space.space]
            // One notification per space: a newer one replaces the older.
            let request = UNNotificationRequest(identifier: "space." + event.space.space, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }

    /// A menu bar app is never "in the background" for macOS; show the banner anyway.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// A click on the notification itself does nothing; only its button acts.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == Category.stopAction,
              let space = response.notification.request.content.userInfo[Category.space] as? String
        else { return }
        let category = response.notification.request.content.categoryIdentifier
        await MainActor.run { stop(space, category: category) }
    }
}
