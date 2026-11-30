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
        deviceKind: UIDevice.current.userInterfaceIdiom == .phone ? DeckProtocol.devicePhone : DeckProtocol.devicePad,
        language: Language(setting: UserDefaults.standard.string(forKey: "language")),
        rememberLanguage: { UserDefaults.standard.set($0.rawValue, forKey: "language") },
        // One tone per status, also when several spaces start to need you at once.
        onEvents: { events in
            if UserDefaults.standard.bool(forKey: "soundNeedsYou"),
               events.contains(where: { $0.kind == .needsYou }) {
                ChimePlayer.shared.play()
            }
        }
    )
    /// Why the listener could not start, in the system's words; without the listener
    /// the Mac cannot reach this app.
    private(set) var listenerProblem: String?
    @ObservationIgnored private var listener: DeckListener?

    init() {
        Task { await self.listen() }
    }

    /// The port to listen on. A Debug build takes another one from `KELPIE_PORT`, so the
    /// UI tests can play the Mac without meeting a real one on the usual port.
    private static var port: UInt16 {
        #if DEBUG
        if let text = ProcessInfo.processInfo.environment["KELPIE_PORT"], let port = UInt16(text) {
            return port
        }
        #endif
        return DeckProtocol.port
    }

    private func listen() async {
        do {
            let listener = try DeckListener(port: Self.port)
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
