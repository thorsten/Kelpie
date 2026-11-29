import AppKit
import Carbon.HIToolbox
import KelpieMacCore

/// The one system-wide shortcut of the app, registered with Carbon's hot key service.
/// That needs no Accessibility permission, unlike watching every key press.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var action: (() -> Void)?
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers the shortcut in place of the current one; nil removes it. False when
    /// macOS refuses, for instance because another app holds the same shortcut.
    @discardableResult
    func set(_ shortcut: KeyShortcut?) -> Bool {
        if let registration {
            UnregisterEventHotKey(registration)
            self.registration = nil
        }
        guard let shortcut else { return true }
        installHandler()
        // 'KLPE'
        let id = EventHotKeyID(signature: 0x4B4C_5045, id: 1)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &registration
        )
        return status == noErr && registration != nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            // Called on the main thread; the hop keeps the menu out of Carbon's handler.
            Task { @MainActor in HotKey.shared.action?() }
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
