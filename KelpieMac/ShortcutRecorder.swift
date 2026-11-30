import AppKit
import KelpieKit
import SwiftUI

/// A line of a form that shows a shortcut, records a new one from the next key press
/// and removes it. While it records, none of the app's shortcuts fire.
struct ShortcutRecorder: View {
    let title: String
    @Binding var shortcut: KeyShortcut?
    let model: AppModel
    let l: Language
    /// True when macOS refused the shortcut that is shown.
    var refused = false

    /// The key monitor while the next key press is taken as the new shortcut.
    @State private var monitor: Any?
    /// Set when the last recorded key press could not serve as a shortcut.
    @State private var needsModifier = false

    private func startRecording() {
        needsModifier = false
        model.suspendShortcut()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // esc gives up; the shortcut that was there stays.
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            var modifiers: KeyShortcut.Modifiers = []
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            guard let key = KeyShortcut.keyLabel(
                keyCode: Int(event.keyCode), characters: event.charactersIgnoringModifiers
            ) else { return nil }
            let recorded = KeyShortcut(keyCode: Int(event.keyCode), modifiers: modifiers, key: key)
            if recorded.isUsable {
                shortcut = recorded
                stopRecording()
            } else {
                needsModifier = true
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.applyShortcut()
    }

    var body: some View {
        Group {
            LabeledContent(title) {
                HStack {
                    if monitor != nil {
                        Text(l.pick("Tastenkombination drücken …", "Press the keys …"))
                            .foregroundStyle(.secondary)
                        Button(Wording.cancel(l)) { stopRecording() }
                    } else {
                        Text(shortcut?.display ?? l.pick("kein Kurzbefehl", "no shortcut"))
                            .monospaced()
                        Button(l.pick("Aufnehmen …", "Record …")) { startRecording() }
                        if shortcut != nil {
                            Button(l.pick("Entfernen", "Remove")) {
                                shortcut = nil
                                model.applyShortcut()
                            }
                        }
                    }
                }
            }
            if needsModifier {
                Text(l.pick(
                    "Diese Taste allein geht nicht: bitte mit ⌃, ⌥ oder ⌘ drücken.",
                    "This key alone will not do: please press it with ⌃, ⌥ or ⌘."
                ))
                    .font(.callout).foregroundStyle(.red)
            } else if refused, monitor == nil {
                Text(l.pick(
                    "macOS hat diesen Kurzbefehl abgelehnt; vermutlich nutzt ihn schon eine andere App.",
                    "macOS refused this shortcut; another app probably uses it already."
                ))
                    .font(.callout).foregroundStyle(.red)
            }
        }
        .onDisappear { if monitor != nil { stopRecording() } }
    }
}
