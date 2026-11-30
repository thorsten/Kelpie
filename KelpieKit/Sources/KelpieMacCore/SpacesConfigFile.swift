import Foundation
import KelpieKit

/// Reads spaces.json and reads it again whenever the file changed on disk
/// (SPEC.md 5.4). Checked on every use, so there is nothing to start or stop.
public final class SpacesConfigFile: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private var stamp: Stamp?
    /// False after a write, so the next read does not trust an equal time stamp.
    private var hasCache = false
    private var cached: Result<SpacesConfig, any Error> = .success(SpacesConfig())

    private struct Stamp: Equatable {
        var modified: Date?
        var size: Int?
    }

    public init(url: URL = SpacesConfig.defaultURL) {
        self.url = url
    }

    public func current() throws -> SpacesConfig {
        try lock.withLock {
            // Not URL.resourceValues: a URL caches those and would hide the change.
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let now = Stamp(
                modified: attributes?[.modificationDate] as? Date,
                size: (attributes?[.size] as? NSNumber)?.intValue
            )
            if stamp != now || !hasCache {
                stamp = now
                hasCache = true
                cached = Result { try SpacesConfig.load(from: url) }
            }
            return try cached.get()
        }
    }

    /// Writes one entry (a space, or `defaults`) into the file, for the settings window.
    /// Only the keys `agent`, `up`, `down`, `hidden`, `notifyFinished`, `icon`, `actions`, `pinned`, `order`, `shortcut`, `agents` and `stopIdleAfterHours` of that entry change: other entries and
    /// keys the app does not know stay as they are. An entry without values is removed.
    /// An invalid file is never overwritten; fix it by hand first.
    public func setEntry(_ entry: SpacesConfig.Entry, for name: String) throws {
        try lock.withLock {
            var root: [String: Any] = [:]
            if FileManager.default.fileExists(atPath: url.path) {
                let data: Data
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    throw SpacesConfigError.invalidFile(error.localizedDescription)
                }
                // Refuse to touch what the app could not read itself.
                _ = try SpacesConfig(data: data)
                root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            }
            let entry = entry.normalized
            var raw = root[name] as? [String: Any] ?? [:]
            raw["agent"] = entry.agent
            raw["up"] = entry.up
            raw["down"] = entry.down
            raw["hidden"] = entry.hidden
            raw["notifyFinished"] = entry.notifyFinished
            raw["icon"] = entry.icon
            raw["pinned"] = entry.pinned
            raw["order"] = entry.order
            raw["shortcut"] = entry.shortcut.map { shortcut -> [String: Any] in
                ["key": shortcut.key, "keyCode": shortcut.keyCode, "modifiers": shortcut.modifiers.rawValue]
            }
            raw["stopIdleAfterHours"] = entry.stopIdleAfterHours
            raw["agents"] = entry.agents.map { agents in
                agents.map { ["name": $0.name, "run": $0.run] }
            }
            raw["actions"] = entry.actions.map { actions in
                actions.map { action -> [String: Any] in
                    var raw: [String: Any] = ["name": action.name, "run": action.run]
                    if action.isTyped { raw["tab"] = true }
                    return raw
                }
            }
            root[name] = raw.isEmpty ? nil : raw

            do {
                var data = try JSONSerialization.data(
                    withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                )
                data.append(0x0A)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            } catch {
                throw SpacesConfigError.invalidFile("cannot be written: \(error.localizedDescription)")
            }
            // Read it again on the next use, whatever the file's time stamp says.
            hasCache = false
        }
    }

    /// The reason the file is unusable, nil when it is fine or absent.
    public var problem: String? {
        do {
            _ = try current()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
