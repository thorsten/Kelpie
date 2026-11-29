import Foundation
import KelpieMacCore
import Testing

struct UpdateCheckTests {
    @Test func readsTheVersionFromGitHubsAnswer() {
        let answer = #"{"tag_name":"v0.4.13","html_url":"https://example.org/x","draft":false,"prerelease":false,"name":"Kelpie 0.4.13"}"#
        #expect(UpdateCheck.version(in: Data(answer.utf8)) == "0.4.13")
        #expect(UpdateCheck.version(in: Data(#"{"tag_name":"1.0"}"#.utf8)) == "1.0")
    }

    @Test func ignoresDraftsPreReleasesAndWhatIsNoVersion() {
        #expect(UpdateCheck.version(in: Data(#"{"tag_name":"v0.5.0","draft":true}"#.utf8)) == nil)
        #expect(UpdateCheck.version(in: Data(#"{"tag_name":"v0.5.0","prerelease":true}"#.utf8)) == nil)
        #expect(UpdateCheck.version(in: Data(#"{"tag_name":"v0.5.0-beta"}"#.utf8)) == nil)
        #expect(UpdateCheck.version(in: Data(#"{"tag_name":"nightly"}"#.utf8)) == nil)
        #expect(UpdateCheck.version(in: Data(#"{"message":"Not Found"}"#.utf8)) == nil)
        #expect(UpdateCheck.version(in: Data("<html>".utf8)) == nil)
    }

    @Test func whatCountsAsAVersion() {
        #expect(UpdateCheck.isVersion("0.4.14"))
        #expect(UpdateCheck.isVersion("12"))
        #expect(!UpdateCheck.isVersion(""))
        #expect(!UpdateCheck.isVersion("0..4"))
        #expect(!UpdateCheck.isVersion("0.4."))
        #expect(!UpdateCheck.isVersion("0.4/../x"))
        #expect(!UpdateCheck.isVersion(String(repeating: "1", count: 33)))
    }

    @Test func comparesGroupByGroupAsNumbers() {
        #expect(UpdateCheck.isNewer("0.4.14", than: "0.4.13"))
        #expect(UpdateCheck.isNewer("0.4.10", than: "0.4.9"))
        #expect(UpdateCheck.isNewer("0.5", than: "0.4.99"))
        #expect(UpdateCheck.isNewer("1.0.0", than: "0.99.99"))
        #expect(UpdateCheck.isNewer("0.4.13.1", than: "0.4.13"))
        #expect(!UpdateCheck.isNewer("0.4.13", than: "0.4.13"))
        #expect(!UpdateCheck.isNewer("0.5", than: "0.5.0"))
        #expect(!UpdateCheck.isNewer("0.4.012", than: "0.4.13"))
        #expect(!UpdateCheck.isNewer("0.4.9", than: "0.4.10"))
        #expect(!UpdateCheck.isNewer("beta", than: "0.4.13"))
        #expect(!UpdateCheck.isNewer("0.4.14", than: ""))
    }

    @Test func asksAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdateCheck.isDue(last: nil, now: now))
        #expect(!UpdateCheck.isDue(last: now - 60, now: now))
        #expect(!UpdateCheck.isDue(last: now - UpdateCheck.interval + 1, now: now))
        #expect(UpdateCheck.isDue(last: now - UpdateCheck.interval, now: now))
        // The clock was set back.
        #expect(UpdateCheck.isDue(last: now + 3600, now: now))
    }

    @Test func theReleasePageIsBuiltFromTheVersionAlone() {
        #expect(UpdateCheck.page(of: "0.4.14")?.absoluteString == "https://github.com/thorsten/Kelpie/releases/tag/v0.4.14")
        #expect(UpdateCheck.page(of: "0.4/../../evil") == nil)
    }
}
