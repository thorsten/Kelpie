import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

@Suite @MainActor struct IdleStopperTests {
    /// 2026-11-30 12:00:00 UTC, in seconds.
    static let noon: TimeInterval = 1_796_040_000

    static let config = SpacesConfig(entries: [
        "defaults": .init(stopIdleAfterHours: 4),
        "phpMyFAQ-4.1": .init(stopIdleAfterHours: 0),
        "Voltopia": .init(stopIdleAfterHours: 1),
    ])

    @Test func theLimitComesFromTheSpaceThenFromTheDefaults() throws {
        #expect(Self.config.stopIdleAfterHours(for: "phpMyFAQ") == 4)
        #expect(Self.config.stopIdleAfterHours(for: "Voltopia") == 1)
        // 0 says never, also against the defaults.
        #expect(Self.config.stopIdleAfterHours(for: "phpMyFAQ-4.1") == nil)
        #expect(SpacesConfig().stopIdleAfterHours(for: "phpMyFAQ") == nil)
        #expect(SpacesConfig(entries: ["A": .init(stopIdleAfterHours: -3)]).stopIdleAfterHours(for: "A") == nil)
        let config = try SpacesConfig(data: Data(#"{"defaults": {"stopIdleAfterHours": 8}, "A": {}}"#.utf8))
        #expect(config.stopIdleAfterHours(for: "A") == 8)
        #expect(SpacesConfig.Entry(stopIdleAfterHours: 0).normalized.isEmpty == false)
    }

    @Test func writesAndRemovesTheLimit() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kelpie-\(UUID().uuidString)/spaces.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = SpacesConfigFile(url: url)
        try file.setEntry(.init(stopIdleAfterHours: 4), for: "defaults")
        try file.setEntry(.init(stopIdleAfterHours: 0), for: "A")
        #expect(try file.current().stopIdleAfterHours(for: "B") == 4)
        #expect(try file.current().stopIdleAfterHours(for: "A") == nil)
        #expect(String(decoding: try Data(contentsOf: url), as: UTF8.self).contains(#""stopIdleAfterHours" : 4"#))
        try file.setEntry(.init(), for: "A")
        #expect(try file.current().stopIdleAfterHours(for: "A") == 4)
    }

    /// phpMyFAQ (t1) and phpMyFAQ-4.1 (t2) are idle in the fixture; both since 11:00.
    func rig(clock: TestClock) async throws -> (Rig, SpaceStore, IdleStopper) {
        let rig = try Rig()
        for terminal in ["t1", "t2"] {
            await rig.hc.setStatusDetail(.init(state: "idle"), of: terminal)
            await rig.hc.setStatusTime(Int(Self.noon - 3600) * 1000, of: terminal)
        }
        let store = SpaceStore(controller: rig.controller, now: { clock.date })
        await store.refresh()
        let config = Self.config
        let stopper = IdleStopper(store: store, hours: { config.stopIdleAfterHours(for: $0) }, now: { clock.date })
        return (rig, store, stopper)
    }

    @Test func stopsASpaceOnceItHasBeenIdleForItsLimit() async throws {
        let clock = TestClock(Self.noon)
        let (rig, store, stopper) = try await rig(clock: clock)
        // One hour of four.
        #expect(await stopper.check().isEmpty)
        clock.set(Self.noon + 3 * 3600 - 1)
        #expect(await stopper.check().isEmpty)
        #expect(await rig.hc.actions.isEmpty)

        clock.set(Self.noon + 3 * 3600)
        // phpMyFAQ-4.1 has been idle just as long, but says never.
        #expect(await stopper.check() == ["phpMyFAQ"])
        #expect(await rig.hc.actions == [.send("t1", "/exit")])
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.state == .off)
        #expect(stopper.notes == [.init(space: "phpMyFAQ", hours: 4, date: clock.date)])

        // Off now: nothing more to do, and the note stays until the space runs again.
        clock.set(Self.noon + 9 * 3600)
        #expect(await stopper.check().isEmpty)
        #expect(stopper.notes.count == 1)
        // Started again: idle anew, from now.
        await rig.hc.setStatusTime(Int(clock.date.timeIntervalSince1970) * 1000, of: "t1")
        #expect(await store.toggle("phpMyFAQ", force: false).ok)
        #expect(await stopper.check().isEmpty)
        #expect(stopper.notes.isEmpty)
    }

    @Test func neverTouchesASpaceThatWorksOrWaits() async throws {
        let clock = TestClock(Self.noon + 100 * 3600)
        let (rig, store, stopper) = try await rig(clock: clock)
        await rig.hc.setStatus("working", of: "t1")
        await store.refresh()
        #expect(await stopper.check().isEmpty)
        await rig.hc.setStatus("blocked", of: "t1")
        await store.refresh()
        #expect(await stopper.check().isEmpty)
        #expect(await rig.hc.actions.isEmpty)
    }

    @Test func anAgentThatStartsToWorkInTheMomentOfTheStopIsLeftAlone() async throws {
        let clock = TestClock(Self.noon + 5 * 3600)
        let (rig, store, stopper) = try await rig(clock: clock)
        // The list the stopper sees still says idle; hc already says working.
        await rig.hc.setStatus("working", of: "t1")
        #expect(await stopper.check().isEmpty)
        #expect(await rig.hc.actions.isEmpty)
        #expect(stopper.notes.isEmpty)
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.state == .busy)
    }

    @Test func aStopThatFailedIsNotTriedAgainForTheSameIdleTime() async throws {
        let clock = TestClock(Self.noon + 5 * 3600)
        let (rig, _, stopper) = try await rig(clock: clock)
        await rig.hc.setSendError(.failed(command: "send", exitCode: 1, kind: nil, message: "boom"), for: "t1")
        #expect(await stopper.check().isEmpty)
        let tries = await rig.hc.calls.count
        clock.set(Self.noon + 6 * 3600)
        #expect(await stopper.check().isEmpty)
        // Not a single further call to hc.
        #expect(await rig.hc.calls.count == tries)
        #expect(stopper.notes.isEmpty)
    }

    @Test func withoutATimeFromHcItCountsFromItsFirstLook() async throws {
        let clock = TestClock(Self.noon)
        let rig = try Rig()
        let store = SpaceStore(controller: rig.controller, now: { clock.date })
        await store.refresh()
        #expect(store.spaces.first { $0.space == "phpMyFAQ" }?.since == nil)
        let stopper = IdleStopper(store: store, hours: { $0 == "phpMyFAQ" ? 2 : nil }, now: { clock.date })
        #expect(await stopper.check().isEmpty)
        clock.set(Self.noon + 2 * 3600 - 1)
        #expect(await stopper.check().isEmpty)
        clock.set(Self.noon + 2 * 3600)
        #expect(await stopper.check() == ["phpMyFAQ"])
        stopper.dismiss("phpMyFAQ")
        #expect(stopper.notes.isEmpty)
    }
}
