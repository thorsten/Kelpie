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
    /// Why notifications cannot be shown, nil while they can.
    private(set) var problem: String?
    @ObservationIgnored private var previous: [SpaceStatus] = []

    private var wantsNeedsYou: Bool {
        // On by default; `bool(forKey:)` alone would read a missing value as off.
        UserDefaults.standard.object(forKey: SettingsKey.notifyNeedsYou) as? Bool ?? true
    }

    private var wantsFinished: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.notifyFinished)
    }

    func watch(_ store: SpaceStore) {
        UNUserNotificationCenter.current().delegate = self
        store.observe { [weak self] spaces in self?.spacesChanged(spaces) }
        settingsChanged()
    }

    /// Asks macOS for permission once one of the switches is on.
    func settingsChanged() {
        guard wantsNeedsYou || wantsFinished else {
            problem = nil
            return
        }
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                problem = granted ? nil : "Mitteilungen sind für Kelpie in den Systemeinstellungen ausgeschaltet."
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func spacesChanged(_ spaces: [SpaceStatus]) {
        let events = SpaceEvent.events(from: previous, to: spaces)
        previous = spaces
        for event in events {
            switch event.kind {
            case .needsYou: guard wantsNeedsYou else { continue }
            case .finished: guard wantsFinished else { continue }
            }
            let content = UNMutableNotificationContent()
            content.title = event.notice.title
            content.body = event.notice.text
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
