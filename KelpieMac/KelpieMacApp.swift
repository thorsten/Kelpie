import AppKit
import KelpieKit
import KelpieMacCore
import SwiftUI

@main
struct KelpieMacApp: App {
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            SpaceMenu(model: model)
        } label: {
            MenuBarIcon(
                isConnected: model.link.isConnected,
                attention: SpaceStatus.attention(in: model.store.spaces)
            )
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(model: model)
        }
    }
}

/// The icon in the menu bar. Filled while an iPad is connected; red when a space needs
/// you, orange while one works, otherwise in the menu bar's own color.
private struct MenuBarIcon: View {
    let isConnected: Bool
    let attention: SpaceState?

    private var symbol: String { isConnected ? "square.grid.3x3.fill" : "square.grid.3x3" }

    var body: some View {
        switch attention {
        case .blocked: Image(nsImage: Self.colored(symbol, .systemRed))
        case .busy: Image(nsImage: Self.colored(symbol, .systemOrange))
        default: Image(systemName: symbol)
        }
    }

    /// The menu bar draws a symbol as a template, in one color, whatever SwiftUI says.
    /// An image that is not a template keeps its color.
    private static func colored(_ symbol: String, _ color: NSColor) -> NSImage {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
            ?? NSImage()
        image.isTemplate = false
        return image
    }
}
