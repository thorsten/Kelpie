import Foundation

/// Finds out whether a newer Kelpie was released (SPEC.md 5.6). The only request
/// Kelpie ever sends to the network, and only when switched on in the settings.
public enum UpdateCheck {
    /// The latest release that is neither a draft nor a pre-release.
    public static let latestURL = URL(string: "https://api.github.com/repos/thorsten/Kelpie/releases/latest")!
    /// At most one request in this time, however often the app starts.
    public static let interval: TimeInterval = 24 * 60 * 60

    /// The page of a version's release. Built here and never taken from an answer.
    public static func page(of version: String) -> URL? {
        guard isVersion(version) else { return nil }
        return URL(string: "https://github.com/thorsten/Kelpie/releases/tag/v\(version)")
    }

    /// Digits in groups separated by dots, like "0.4.14"; at most 32 characters.
    public static func isVersion(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return text.utf8.count <= 32 && !parts.isEmpty
            && parts.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (0x30...0x39).contains($0) } }
    }

    /// The version in the answer of `latestURL`: `tag_name` without its "v". Nil for a
    /// draft, a pre-release, and anything that is not a plain version.
    public static func version(in data: Data) -> String? {
        struct Answer: Decodable {
            let tag_name: String
            let draft: Bool?
            let prerelease: Bool?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              answer.draft != true, answer.prerelease != true
        else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        return isVersion(version) ? version : nil
    }

    /// Compares group by group as numbers: 0.4.10 is newer than 0.4.9, and 0.5 is as
    /// new as 0.5.0. False if either is not a plain version.
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard isVersion(candidate), isVersion(installed) else { return false }
        func groups(_ text: String) -> [Substring] {
            // Without leading zeros the longer number is the larger one.
            text.split(separator: ".").map { group in
                let trimmed = group.drop { $0 == "0" }
                return trimmed.isEmpty ? "0" : trimmed
            }
        }
        var a = groups(candidate), b = groups(installed)
        while a.count < b.count { a.append("0") }
        while b.count < a.count { b.append("0") }
        for (x, y) in zip(a, b) where x != y {
            return x.count != y.count ? x.count > y.count : x > y
        }
        return false
    }

    /// Whether the last request is long enough ago. A time in the future (the clock
    /// was set back) counts as never.
    public static func isDue(last: Date?, now: Date) -> Bool {
        guard let last, last <= now else { return true }
        return now.timeIntervalSince(last) >= interval
    }
}

/// Where the latest released version comes from.
public protocol ReleaseSource: Sendable {
    /// The latest version, nil when the answer names none.
    func latestVersion() async throws -> String?
}

public enum ReleaseSourceError: Error, Equatable, Sendable {
    case status(Int)
}

/// Asks GitHub. No cookies, no cache, nothing about the user or this Mac in the request.
public struct GitHubReleaseSource: ReleaseSource {
    public init() {}

    public func latestVersion() async throws -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: UpdateCheck.latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Kelpie", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ReleaseSourceError.status(http.statusCode)
        }
        return UpdateCheck.version(in: data)
    }
}
