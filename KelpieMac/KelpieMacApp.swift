import KelpieKit
import KelpieMacCore
import SwiftUI

@main
struct KelpieMacApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            SpaceMenu(model: model)
        } label: {
            // Filled while an iPad is connected (from step 5 on).
            Image(systemName: "square.grid.3x3")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(model: model)
        }
    }
}
