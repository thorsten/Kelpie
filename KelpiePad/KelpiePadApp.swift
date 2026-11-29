import KelpieKit
import KelpiePadCore
import SwiftUI
import UIKit

@MainActor
@Observable
final class PadApp {
    let deck = DeckModel(deviceName: UIDevice.current.name)
    /// Why the listener could not start; without it the Mac cannot reach this app.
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
            listenerProblem = "Port \(DeckProtocol.port) lässt sich nicht öffnen: \(error.localizedDescription)"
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
