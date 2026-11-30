import KelpieKit
import SwiftUI
import WidgetKit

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
        BoardView(snapshot: entry.snapshot, size: size)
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
