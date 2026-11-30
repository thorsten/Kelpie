#if DEBUG
import AppKit
import Foundation
import KelpieKit
import KelpieMacCore

/// Debug builds only: invented spaces instead of the real `hc`, for screenshots that
/// show no real project names.
///
///     open -n --env KELPIE_DEMO=1 Kelpie.app --args -language en
///
/// With `KELPIE_SHOW_MENU=<file>` the app also opens its own menu after a few seconds
/// and creates that file just before, so a script knows when to take the picture.
@MainActor
enum Demo {
    static var isOn: Bool { ProcessInfo.processInfo.environment["KELPIE_DEMO"] == "1" }

    static func makeClient() -> FakeHcClient {
        func shell(_ address: String, _ place: String) -> HcTerminal {
            HcTerminal(address: address, agent: "zsh", where: place)
        }
        func agent(_ address: String, _ place: String, _ status: String) -> HcTerminal {
            HcTerminal(address: address, agent: "claude-code", status: status, where: place)
        }
        return FakeHcClient(terminals: [
            agent("t1", "website / 1", "working"), shell("t2", "website / 2"),
            agent("t3", "api / 1", "idle"),
            agent("t4", "billing / 1", "blocked"),
            agent("t14", "payments / 1", "blocked"),
            shell("t5", "blog / 1"),
            agent("t6", "data-pipeline / 1", "working"),
            shell("t7", "design-system / 1"),
            agent("t8", "docs.example.org / 1", "idle"),
            shell("t9", "infra / 1"),
            agent("t10", "mobile-app / 1", "error"),
            shell("t12", "sandbox / 1"),
            agent("t13", "support-bot / 1", "idle"),
        ])
    }

    /// With `KELPIE_DEMO_HC_VERSION=<version>` the invented `hc` reports that version,
    /// to see the notice for a version Kelpie was not checked against.
    static var hcVersion: String? { ProcessInfo.processInfo.environment["KELPIE_DEMO_HC_VERSION"] }

    /// With `KELPIE_DEMO_UPDATE=<version>` the menu shows the notice that this version
    /// was released (if it is newer than the app). The demo sends no request.
    static var update: String? { ProcessInfo.processInfo.environment["KELPIE_DEMO_UPDATE"] }

    /// With `KELPIE_DEMO_HOOK=1` the space "blog" has an `up` hook that fails, and the
    /// demo toggles it once, so the menu shows what a failed hook looks like.
    static var showsFailedHook: Bool { ProcessInfo.processInfo.environment["KELPIE_DEMO_HOOK"] == "1" }
    nonisolated static let hookSpace = "blog"
    nonisolated static let config = SpacesConfig(entries: [
        // Every invented space can be started with a second agent.
        SpacesConfig.defaultsKey: .init(agents: [NamedAgent(name: "Codex", run: "sandbox run codex")]),
        hookSpace: .init(up: "docker compose up -d"),
        "api-gateway": .init(actions: [
            SpaceAction(name: "Run tests", run: "make test"),
            SpaceAction(name: "Restart containers", run: "docker compose restart"),
            SpaceAction(name: "Dev server", run: "npm run dev", tab: true),
        ]),
    ])
    nonisolated static let hooks = FakeHookRunner()

    static func failHook() async {
        let output = [
            "Container blog-db-1  Starting",
            "Error response from daemon: driver failed programming external connectivity",
            "Bind for 0.0.0.0:5432 failed: port is already allocated",
        ]
        await hooks.setFailure(HookError(command: "docker compose up -d", reason: output[2], output: output))
    }

    static func fill(_ client: FakeHcClient) async {
        await client.setStatusDetail(.init(state: "working", msg: "Running the test suite", progress: 40), of: "t1")
        await client.setStatusDetail(.init(state: "blocked", msg: "May I run the database migration?", kind: "permission"), of: "t4")
        await client.setStatusDetail(.init(state: "blocked", kind: "permission"), of: "t14")
        await client.setStatusDetail(.init(state: "working", msg: "Refactoring the import job"), of: "t6")
        await client.setStatusDetail(.init(state: "error", msg: "API rate limit reached"), of: "t10")
    }

    /// Stands in for the iPad: a connection that says hello and then stays quiet.
    struct Transport: DeckTransport {
        var name: String { "demo" }

        func connect() async throws -> any DeckConnection {
            Connection()
        }
    }

    final class Connection: DeckConnection, @unchecked Sendable {
        let incoming: AsyncThrowingStream<Data, any Error>
        private let continuation: AsyncThrowingStream<Data, any Error>.Continuation

        init() {
            (incoming, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
            continuation.yield(DeckCodec.encode(.hello(version: DeckProtocol.version, host: "iPad mini")))
        }

        func send(_ data: Data) async throws {}

        func close() {
            continuation.finish()
        }
    }

    /// Clicks the app's own menu bar item. The click returns only when the menu closes.
    static func showMenuIfAsked() {
        guard let marker = ProcessInfo.processInfo.environment["KELPIE_SHOW_MENU"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            let button = StatusItem.button
            FileManager.default.createFile(atPath: marker, contents: Data((button == nil ? "no button" : "ok").utf8))
            button?.performClick(nil)
        }
    }
}
#endif
