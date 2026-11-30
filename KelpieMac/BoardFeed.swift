import AppKit
import KelpieKit
import WidgetKit

/// Keeps the desktop widget up to date: writes the list into the container the app
/// shares with its widget and asks the system to draw the widget anew. Only when what
/// the widget shows has changed, since the system rations those requests.
@MainActor
final class BoardFeed {
    /// Nil in a build without a development team; there is no widget to feed then.
    private let url = BoardSnapshot.sharedURL()
    private var last: BoardSnapshot?

    func update(_ spaces: [SpaceStatus], isRunning: Bool = true) {
        guard let url else { return }
        var snapshot = BoardSnapshot(spaces, language: AppLanguage.current, date: Date())
        snapshot.isRunning = isRunning
        if let last, snapshot.showsTheSame(as: last) { return }
        do {
            try snapshot.write(to: url)
            last = snapshot
            WidgetCenter.shared.reloadTimelines(ofKind: BoardSnapshot.widgetKind)
        } catch {
            // The widget keeps what it has; the next change tries again.
        }
    }
}
