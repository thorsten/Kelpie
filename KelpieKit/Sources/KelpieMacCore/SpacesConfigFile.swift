import Foundation
import KelpieKit

/// Reads spaces.json and reads it again whenever the file changed on disk
/// (SPEC.md 5.4). Checked on every use, so there is nothing to start or stop.
public final class SpacesConfigFile: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private var stamp: Stamp?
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
            if stamp != now {
                stamp = now
                cached = Result { try SpacesConfig.load(from: url) }
            }
            return try cached.get()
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
