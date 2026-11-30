import Foundation

/// What a button in the Mac's desktop widget asks the Mac app to do (SPEC.md 5.9). The
/// widget runs in the sandbox and cannot reach `hc`; it leaves a small file in the
/// container it shares with the app, and the app picks it up.
public struct BoardRequest: Codable, Sendable, Equatable {
    public enum Action: String, Codable, Sendable {
        /// Start the space if it is off; otherwise do nothing.
        case start
        /// Stop the space if an agent runs in it; otherwise do nothing.
        case stop
    }

    public var id: String
    public var space: String
    public var action: Action
    /// When the button was pressed.
    public var date: Date

    public init(id: String = UUID().uuidString, space: String, action: Action, date: Date) {
        self.id = id
        self.space = space
        self.action = action
        self.date = date
    }

    /// A request older than this is dropped: a press from a time when the app did not
    /// run must not act minutes later.
    public static let maxAge: TimeInterval = 20

    /// The folder for requests, next to the snapshot.
    public static func folder(nextTo snapshot: URL) -> URL {
        snapshot.deletingLastPathComponent().appending(path: "requests", directoryHint: .isDirectory)
    }

    /// Leaves the request as a file of its own, written in one step.
    public func write(into folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(self).write(
            to: folder.appending(path: id + ".json", directoryHint: .notDirectory), options: .atomic
        )
    }

    /// Takes every request out of the folder and returns those that are still fresh,
    /// oldest first. Files that are not requests are removed as well.
    public static func take(from folder: URL, now: Date) -> [BoardRequest] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var found: [BoardRequest] = []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let request = try? decoder.decode(BoardRequest.self, from: data) {
                found.append(request)
            }
            try? FileManager.default.removeItem(at: file)
        }
        return found
            .filter { abs(now.timeIntervalSince($0.date)) <= maxAge }
            .sorted { $0.date < $1.date }
    }
}
