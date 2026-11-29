import Foundation

public enum SpaceHook: String, Sendable, Equatable {
    case up
    case down
}

public enum SpacesConfigError: Error, Equatable, Sendable, LocalizedError {
    case invalidFile(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidFile(reason): "spaces.json is not valid: \(reason)"
        }
    }
}

/// `~/.config/kelpie/spaces.json` (SPEC.md 5.4). A space's own entry wins over
/// `defaults`; without either, the fallback agent command applies and there are no hooks.
public struct SpacesConfig: Sendable, Equatable {
    public static let builtInAgent = "sandbox run claude"
    public static let noAgent = "none"
    public static let defaultsKey = "defaults"

    public struct Entry: Codable, Sendable, Equatable {
        public var agent: String?
        public var up: String?
        public var down: String?

        public init(agent: String? = nil, up: String? = nil, down: String? = nil) {
            self.agent = agent
            self.up = up
            self.down = down
        }
    }

    public var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public init(data: Data) throws {
        do {
            entries = try JSONDecoder().decode([String: Entry].self, from: data)
        } catch {
            throw SpacesConfigError.invalidFile(String(describing: error))
        }
    }

    #if os(macOS)
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".config/kelpie/spaces.json", directoryHint: .notDirectory)
    }
    #endif

    /// A missing file is the empty configuration; an unreadable or invalid one is an error.
    public static func load(from url: URL) throws -> SpacesConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return SpacesConfig() }
        do {
            return try SpacesConfig(data: Data(contentsOf: url))
        } catch let error as SpacesConfigError {
            throw error
        } catch {
            throw SpacesConfigError.invalidFile(String(describing: error))
        }
    }

    private func value(_ key: KeyPath<Entry, String?>, for space: String) -> String? {
        let candidates = space == Self.defaultsKey ? [entries[space]] : [entries[space], entries[Self.defaultsKey]]
        for case let entry? in candidates {
            if let value = entry[keyPath: key] {
                // An entry that sets the key decides, even when it sets it to "".
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    /// The command that starts the agent, or nil when the space is configured with `none`.
    public func agentCommand(for space: String, fallback: String = SpacesConfig.builtInAgent) -> String? {
        let command = value(\.agent, for: space) ?? fallback
        return command == Self.noAgent ? nil : command
    }

    public func hook(_ hook: SpaceHook, for space: String) -> String? {
        switch hook {
        case .up: value(\.up, for: space)
        case .down: value(\.down, for: space)
        }
    }
}
