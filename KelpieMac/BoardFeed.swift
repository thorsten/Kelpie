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
    private var watcher: Task<Void, Never>?

    /// Picks up what the widget's buttons ask for and hands each request on. Presses
    /// from before now are dropped first: the app was not there to hear them.
    func watchRequests(_ handle: @escaping @MainActor (BoardRequest) -> Void) {
        guard let url, watcher == nil else { return }
        let folder = BoardRequest.folder(nextTo: url)
        _ = BoardRequest.take(from: folder, now: .distantFuture)
        watcher = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                for request in BoardRequest.take(from: folder, now: Date()) {
                    handle(request)
                }
            }
        }
    }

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
