import AppKit
import Carbon.HIToolbox
import KelpieKit
import KelpieMacCore

/// The app's system-wide shortcuts, registered with Carbon's hot key service.
/// That needs no Accessibility permission, unlike watching every key press.
@MainActor
final class HotKey {
    static let shared = HotKey()
    private var registered: [UInt32: (reference: EventHotKeyRef, action: () -> Void)] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    /// Registers one more shortcut. False when macOS refuses, for instance because
    /// another app holds the same shortcut.
    @discardableResult
    func add(_ shortcut: KeyShortcut, action: @escaping () -> Void) -> Bool {
        installHandler()
        // 'KLPE'
        let id = EventHotKeyID(signature: 0x4B4C_5045, id: nextID)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &reference
        )
        guard status == noErr, let reference else { return false }
        registered[nextID] = (reference, action)
        nextID += 1
        return true
    }

    /// Gives every shortcut back.
    func removeAll() {
        for entry in registered.values {
            UnregisterEventHotKey(entry.reference)
        }
        registered = [:]
    }

    private func pressed(_ id: UInt32) {
        registered[id]?.action()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard status == noErr else { return status }
            let number = id.id
            // Called on the main thread; the hop keeps menus and alerts out of Carbon's handler.
            Task { @MainActor in HotKey.shared.pressed(number) }
            return noErr
        }, 1, &pressed, nil, &handler)
    }
}

/// The app's item in the menu bar. `MenuBarExtra` offers no way to open its menu from
/// code, so the item's button is looked up and clicked.
@MainActor
enum StatusItem {
    static var button: NSStatusBarButton? {
        func find(_ view: NSView?) -> NSStatusBarButton? {
            guard let view else { return nil }
            if let button = view as? NSStatusBarButton { return button }
            return view.subviews.lazy.compactMap(find).first
        }
        return NSApp.windows.lazy
            .filter { $0.className.contains("StatusBar") }
            .compactMap { find($0.contentView) }
            .first
    }

    /// Opens the menu, or closes it when it is open. Returns when the menu closes.
    static func toggleMenu() {
        button?.performClick(nil)
    }
}
