import KelpieKit
import SwiftUI

/// How much room the widget has.
enum BoardSize {
    case small
    case medium
    case large

    /// How many spaces fit into the list.
    var rows: Int {
        switch self {
        case .small: 0
        case .medium: 4
        case .large: 12
        }
    }
}

extension SpaceState {
    /// The colors of the buttons on the iPad, so a state looks the same everywhere.
    var widgetColor: Color {
        switch self {
        case .off: Color(white: 0.5)
        case .idle: Color(red: 0.16, green: 0.62, blue: 0.31)
        case .busy: Color(red: 0.88, green: 0.53, blue: 0.0)
        case .blocked: Color(red: 0.84, green: 0.19, blue: 0.16)
        }
    }
}

/// The widget's content for one size. Plain SwiftUI without WidgetKit, so it can be
/// drawn anywhere.
struct BoardView: View {
    /// Nil while the app has never written a list.
    let snapshot: BoardSnapshot?
    let size: BoardSize
    /// Builds the button at the end of a space's line; nil for a widget that only
    /// shows. Handed in, so this file needs neither WidgetKit nor an intent.
    var control: ((BoardSnapshot.Entry, Language) -> AnyView)?

    private var l: Language { snapshot?.language ?? .system }

    var body: some View {
        if let snapshot {
            switch size {
            case .small: summary(snapshot)
            case .medium:
                HStack(alignment: .top, spacing: 14) {
                    summary(snapshot).frame(maxWidth: .infinity, alignment: .leading)
                    list(snapshot, withState: false).frame(maxWidth: .infinity, alignment: .leading)
                }
            case .large:
                VStack(alignment: .leading, spacing: 10) {
                    header(snapshot)
                    list(snapshot, withState: true)
                    Spacer(minLength: 0)
                    footer(snapshot)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Kelpie").font(.headline)
                Text(l.pick(
                    "Kelpie starten, dann erscheinen hier die Spaces.",
                    "Start Kelpie, and the spaces appear here."
                ))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// What a line's button looks like: small enough not to make the line taller.
    static func controlLabel(start: Bool) -> some View {
        Image(systemName: start ? "play.fill" : "stop.fill")
            .font(.system(size: 8, weight: .bold))
            .frame(width: 22, height: 16)
            .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }

    private func dot(_ state: SpaceState) -> some View {
        Circle().fill(state.widgetColor).frame(width: 9, height: 9)
    }

    /// When the list is from, and that it is old if the app has quit.
    private func footer(_ snapshot: BoardSnapshot) -> some View {
        let time = snapshot.date.formatted(date: .omitted, time: .shortened)
        return Text(snapshot.isRunning
            ? l.pick("Stand \(time)", "As of \(time)")
            : l.pick("Kelpie läuft nicht · Stand \(time)", "Kelpie is not running · as of \(time)"))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }

    /// The counts per state, what needs you first.
    private func summary(_ snapshot: BoardSnapshot) -> some View {
        let lines = snapshot.summary()
        return VStack(alignment: .leading, spacing: 6) {
            Text("Kelpie").font(.headline)
            if lines.isEmpty {
                Text(snapshot.allOffText()).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(lines, id: \.state) { line in
                HStack(spacing: 6) {
                    dot(line.state)
                    Text(line.text)
                        .font(.callout.weight(line.state == .blocked ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
            footer(snapshot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// One line for the large widget: the name and the counts side by side.
    private func header(_ snapshot: BoardSnapshot) -> some View {
        HStack(spacing: 10) {
            Text("Kelpie").font(.headline)
            ForEach(snapshot.summary(), id: \.state) { line in
                HStack(spacing: 4) {
                    dot(line.state)
                    Text(line.text).font(.caption).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// The first spaces of the menu's list, and how many more there are.
    private func list(_ snapshot: BoardSnapshot, withState: Bool) -> some View {
        let shown = snapshot.spaces.prefix(size.rows)
        let rest = snapshot.spaces.count - shown.count
        return VStack(alignment: .leading, spacing: withState ? 6 : 5) {
            ForEach(shown) { space in
                HStack(spacing: 6) {
                    dot(space.state)
                    Text(space.name)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(space.state == .off ? .secondary : .primary)
                    if withState {
                        Spacer(minLength: 6)
                        Text(space.stateLabel(l)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else if control != nil {
                        Spacer(minLength: 4)
                    }
                    // Only while the app runs is there someone to do it.
                    if let control, snapshot.isRunning {
                        control(space, l)
                    }
                }
            }
            if rest > 0 {
                Text(l.pick("und \(rest) weitere", "and \(rest) more"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if snapshot.spaces.isEmpty {
                Text(snapshot.allOffText()).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
