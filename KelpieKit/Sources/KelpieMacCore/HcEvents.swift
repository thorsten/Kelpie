import Foundation

/// One line of `hc events` (docs/findings.md, point 2). Kelpie uses the stream only to
/// learn when to run `hc ls` again, so only the kind of line matters.
public enum HcEventLine: Sendable, Equatable {
    /// The first line, or the fresh snapshot after `missed`.
    case snapshot
    case event(type: String, terminal: String?)
    case heartbeat
    case missed
    /// Anything else, including lines that are not JSON.
    case other

    private struct Line: Decodable {
        struct Params: Decodable {
            var type: String?
            var terminal: String?
        }
        var method: String?
        var params: Params?
        var seq: Int?
    }

    public static func parse(_ line: String) -> HcEventLine {
        guard let decoded = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) else { return .other }
        switch decoded.method {
        case "event":
            guard let type = decoded.params?.type else { return .other }
            return .event(type: type, terminal: decoded.params?.terminal)
        case "heartbeat": return .heartbeat
        case "missed": return .missed
        case nil: return decoded.seq == nil ? .other : .snapshot
        default: return .other
        }
    }

    /// Event types after which the space list may look different.
    public static let refreshingTypes: Set<String> = [
        "created", "finished", "removed", "lost", "restarted", "status", "labels",
    ]

    public var triggersRefresh: Bool {
        switch self {
        case .snapshot, .missed: true
        case let .event(type, _): Self.refreshingTypes.contains(type)
        case .heartbeat, .other: false
        }
    }
}

public protocol HcEventSource: Sendable {
    /// Follows `hc events` until the stream is cancelled or `hc` exits.
    func lines() -> AsyncThrowingStream<HcEventLine, Error>
}

#if os(macOS)
public struct ProcessHcEventSource: HcEventSource {
    private let path: @Sendable () -> String

    public init(path: @escaping @Sendable () -> String) {
        self.path = path
    }

    private final class Child: @unchecked Sendable {
        let process = Process()
        let stdout = Pipe()
    }

    public func lines() -> AsyncThrowingStream<HcEventLine, Error> {
        let path = path()
        return AsyncThrowingStream { continuation in
            let child = Child()
            var environment = ProcessInfo.processInfo.environment
            environment.removeValue(forKey: "HC_TERMINAL_ID")
            child.process.executableURL = URL(fileURLWithPath: path)
            child.process.arguments = ["events", "--json"]
            child.process.environment = environment
            child.process.standardInput = FileHandle.nullDevice
            child.process.standardOutput = child.stdout
            child.process.standardError = FileHandle.nullDevice
            let reader = Task.detached {
                do {
                    try child.process.run()
                    for try await line in child.stdout.fileHandleForReading.bytes.lines {
                        continuation.yield(HcEventLine.parse(line))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                // Ends the `hc events` process of this app, not a terminal.
                if child.process.isRunning { child.process.terminate() }
            }
        }
    }
}
#endif
