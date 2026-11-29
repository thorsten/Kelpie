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

    func watch(_ store: SpaceStore, config: @escaping () -> SpacesConfig) {
        self.config = config
        UNUserNotificationCenter.current().delegate = self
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

    private func spacesChanged(_ spaces: [SpaceStatus]) {
        let events = SpaceEvent.events(from: previous, to: spaces)
        previous = spaces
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
}
