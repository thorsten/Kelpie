import Foundation

/// What the Mac's desktop widget shows: the list of the menu, reduced to what a glance
/// needs. The Mac app writes it to a file both can reach; the widget only reads
/// (SPEC.md 5.9). No texts of agents are in it, so it changes only when a state does.
public struct BoardSnapshot: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public var name: String
        public var state: SpaceState
        /// True when the space is `blocked` because of an error, not a question.
        public var hasError: Bool

        public var id: String { name }

        public init(name: String, state: SpaceState, hasError: Bool = false) {
            self.name = name
            self.state = state
            self.hasError = hasError
        }

        /// The state in one word, as the menu and the buttons say it.
        public func stateLabel(_ language: Language) -> String {
            hasError ? language.pick("Fehler", "Error") : state.label(language)
        }
    }

    /// The shown spaces, in the order of the menu.
    public var spaces: [Entry]
    /// The language chosen in the app.
    public var language: Language
    /// False once the app has quit: the list is then the last one it knew.
    public var isRunning: Bool
    /// When the list last changed.
    public var date: Date

    public init(spaces: [Entry], language: Language, isRunning: Bool = true, date: Date) {
        self.spaces = spaces
        self.language = language
        self.isRunning = isRunning
        self.date = date
    }

    public init(_ spaces: [SpaceStatus], language: Language, date: Date) {
        self.init(
            spaces: spaces.map { Entry(name: $0.space, state: $0.state, hasError: $0.hasError) },
            language: language, date: date
        )
    }

    /// The same list and language, whenever it was written: nothing to redraw.
    public func showsTheSame(as other: BoardSnapshot) -> Bool {
        spaces == other.spaces && language == other.language && isRunning == other.isRunning
    }

    public func count(_ state: SpaceState) -> Int {
        spaces.filter { $0.state == state }.count
    }

    /// One line per state that occurs among the running spaces, what needs you first:
    /// "2 brauchen dich", "1 arbeitet", "3 bereit".
    public func summary() -> [(state: SpaceState, text: String)] {
        let l = language
        func line(_ state: SpaceState, _ one: String, _ many: String) -> (SpaceState, String)? {
            let number = count(state)
            return number == 0 ? nil : (state, "\(number) " + (number == 1 ? one : many))
        }
        return [
            line(.blocked, l.pick("braucht dich", "needs you"), l.pick("brauchen dich", "need you")),
            line(.busy, l.pick("arbeitet", "working"), l.pick("arbeiten", "working")),
            line(.idle, l.pick("bereit", "ready"), l.pick("bereit", "ready")),
        ].compactMap { $0 }
    }

    /// What to say when no space runs.
    public func allOffText() -> String {
        spaces.isEmpty
            ? language.pick("Keine Spaces", "No spaces")
            : language.pick("Alle Spaces sind aus", "All spaces are off")
    }

    // MARK: The file

    public static let fileName = "board.json"
    /// The widget's kind, by which the app asks the system to draw it anew.
    public static let widgetKind = "KelpieBoard"
    /// The key in both Info.plists that names the app group the two share.
    public static let appGroupKey = "KelpieAppGroup"

    /// The file in the container the app and its widget share. Nil in a build without
    /// a development team, which has no such container.
    public static func sharedURL(bundle: Bundle = .main) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: appGroupKey) as? String,
              !group.isEmpty, !group.hasPrefix("."),
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return folder.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Writes the snapshot, replacing the file in one step.
    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Nil for a missing file and for one that is not a snapshot.
    public static func read(from url: URL) -> BoardSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(BoardSnapshot.self, from: data)
    }
}
