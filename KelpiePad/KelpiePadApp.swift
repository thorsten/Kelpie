import KelpieKit
import KelpiePadCore
import SwiftUI
import UIKit

@MainActor
@Observable
final class PadApp {
    /// The language the Mac asked for last time; before the first connection the system's.
    let deck = DeckModel(
        deviceName: UIDevice.current.name,
        language: Language(setting: UserDefaults.standard.string(forKey: "language")),
        rememberLanguage: { UserDefaults.standard.set($0.rawValue, forKey: "language") }
    )
    /// Why the listener could not start, in the system's words; without the listener
    /// the Mac cannot reach this app.
    private(set) var listenerProblem: String?
    @ObservationIgnored private var listener: DeckListener?

    init() {
        Task { await self.listen() }
    }

    private func listen() async {
        do {
            let listener = try DeckListener()
            let deck = deck
            try await listener.start { connection in
                Task { @MainActor in deck.accept(connection) }
            }
            self.listener = listener
        } catch {
            listenerProblem = error.localizedDescription
        }
    }
}

@main
struct KelpiePadApp: App {
    @State private var app = PadApp()

    var body: some Scene {
        WindowGroup {
            DeckView(deck: app.deck, listenerProblem: app.listenerProblem)
                .preferredColorScheme(.dark)
        }
    }
}
