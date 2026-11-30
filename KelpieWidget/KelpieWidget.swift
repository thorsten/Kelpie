import AppIntents
import KelpieKit
import SwiftUI
import WidgetKit

/// The button at the end of a space's line. It runs here, in the widget's sandbox,
/// where `hc` is out of reach: it only leaves a request for the Mac app (see
/// `BoardRequest`), which does what a click in its menu does.
struct WidgetToggleIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Space from the Widget"
    /// Not an action for the Shortcuts app; those are the Mac app's.
    static let isDiscoverable = false

    @Parameter(title: "Space")
    var space: String
    /// True to start the space, false to stop it.
    @Parameter(title: "Start")
    var start: Bool

    init() {}

    init(space: String, start: Bool) {
        self.space = space
        self.start = start
    }

    func perform() async throws -> some IntentResult {
        if let snapshot = BoardSnapshot.sharedURL() {
            try BoardRequest(space: space, action: start ? .start : .stop, date: Date())
                .write(into: BoardRequest.folder(nextTo: snapshot))
        }
        return .result()
    }
}

extension BoardView {
    /// A space that is off gets a button to start it, every other one to stop it.
    static func toggleButton(_ space: BoardSnapshot.Entry, _ l: Language) -> AnyView {
        let start = space.state == .off
        return AnyView(
            Button(intent: WidgetToggleIntent(space: space.name, start: start)) {
                BoardView.controlLabel(start: start)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(start
                ? l.pick("\(space.name) starten", "Start \(space.name)")
                : l.pick("\(space.name) stoppen", "Stop \(space.name)"))
        )
    }
}

/// One moment of the widget: the list as the app wrote it last.
struct BoardEntry: TimelineEntry {
    let date: Date
    let snapshot: BoardSnapshot?
}

/// Reads the file the Mac app writes into the shared container. The app asks for a new
/// timeline whenever the list changes; the widget itself looks again now and then, in
/// case that request was lost.
struct BoardProvider: TimelineProvider {
    /// Invented spaces for the widget gallery, where nothing real should show.
    static let sample = BoardSnapshot(
        spaces: [
            .init(name: "billing", state: .blocked),
            .init(name: "website", state: .busy),
            .init(name: "api", state: .idle),
            .init(name: "docs.example.org", state: .idle),
            .init(name: "blog", state: .off),
            .init(name: "sandbox", state: .off),
        ],
        language: .system, date: Date()
    )

    private var current: BoardEntry {
        BoardEntry(date: Date(), snapshot: BoardSnapshot.sharedURL().flatMap(BoardSnapshot.read(from:)))
    }

    func placeholder(in context: Context) -> BoardEntry {
        BoardEntry(date: Date(), snapshot: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (BoardEntry) -> Void) {
        completion(context.isPreview ? BoardEntry(date: Date(), snapshot: Self.sample) : current)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<BoardEntry>) -> Void) {
        completion(Timeline(entries: [current], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

/// Picks the content for the size the widget was given.
struct BoardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry

    var body: some View {
        BoardView(snapshot: entry.snapshot, size: size, control: BoardView.toggleButton)
            .containerBackground(.fill.tertiary, for: .widget)
    }

    private var size: BoardSize {
        switch family {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        default: .medium
        }
    }
}

struct BoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: BoardSnapshot.widgetKind, provider: BoardProvider()) { entry in
            BoardWidgetView(entry: entry)
        }
        .configurationDisplayName("Kelpie")
        .description("Your Herdr spaces and their state.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct KelpieWidgetBundle: WidgetBundle {
    var body: some Widget {
        BoardWidget()
    }
}
