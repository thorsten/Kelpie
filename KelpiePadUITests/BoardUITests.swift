import KelpieKit
import XCTest

/// The board on the iPad and the iPhone, looked at through the app's real user
/// interface in a simulator. The test plays the Mac (see `FakeMac`), so what it checks
/// is what a person sees and what a touch sends.
@MainActor
final class BoardUITests: XCTestCase {
    private var app: XCUIApplication!
    private var mac: FakeMac!

    private static func agent(
        _ status: String, _ msg: String? = nil, kind: String? = nil, progress: Int? = nil,
        name: String = "claude-code", tab: Int = 1
    ) -> AgentStatus {
        AgentStatus(address: "t\(tab)", agent: name, status: status, msg: msg, kind: kind, progress: progress, tab: tab)
    }

    /// Invented spaces, in the order the Mac would send them: what needs you first.
    static let spaces: [SpaceStatus] = [
        SpaceStatus(space: "billing", state: .blocked, terminals: 3, agents: [
            agent("blocked", "May I run the database migration?", kind: "permission"),
            agent("working", "Writing tests", progress: 40, name: "codex", tab: 2),
        ]),
        SpaceStatus(space: "payments", state: .blocked, terminals: 2, agents: [agent("blocked", kind: "permission")]),
        SpaceStatus(space: "website", state: .busy, terminals: 2, agents: [agent("working", "Running the test suite")]),
        SpaceStatus(space: "api", state: .idle, terminals: 2, agents: [agent("idle")]),
        SpaceStatus(
            space: "blog", state: .off, terminals: 2, agents: [],
            actions: ["Tests", "Dev server"], typed: ["Dev server"], starters: ["Codex", "Gemini"]
        ),
        SpaceStatus(space: "sandbox", state: .off, terminals: 1, agents: []),
    ]

    /// How long to wait for something to show. Long, because a simulator on a shared
    /// machine can take seconds for a single look at the screen; a wait ends as soon
    /// as the thing is there.
    static let patience: TimeInterval = 30

    /// A step without which the rest of a test says nothing.
    private struct Missing: Error, CustomStringConvertible {
        let description: String
    }

    override func setUp() async throws {
        // Not false: XCTest then interrupts an async test from the main thread and
        // waits there for the async tearDown, which needs that thread. A step that
        // must not fail throws instead.
        continueAfterFailure = true
    }

    override func tearDown() async throws {
        await mac?.disconnect()
        app?.terminate()
        // The next test launches the app anew; let this one be gone first.
        _ = app?.wait(for: .notRunning, timeout: Self.patience)
    }

    /// Starts the app on a port of its own and connects the fake Mac to it.
    private func start(_ language: Language, spaces: [SpaceStatus] = BoardUITests.spaces) async throws {
        let port = FakeMac.freePort()
        app = XCUIApplication()
        app.launchEnvironment["KELPIE_PORT"] = String(port)
        app.launch()
        mac = try await FakeMac(port: port, language: language, spaces: spaces)
        await mac.start()
        // Generous: the first launch in a fresh simulator takes its time.
        try require(button("billing").waitForExistence(timeout: 30), "the board did not appear")
    }

    private func require(_ condition: Bool, _ what: String) throws {
        if !condition { throw Missing(description: what) }
    }

    /// The button of a space. Its spoken label starts with the space's name.
    private func button(_ space: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", space + ", ")).firstMatch
    }

    private func waitForLabel(_ space: String, toContain text: String, timeout: TimeInterval = BoardUITests.patience) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: button(space))
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
            "\(space) never said \(text); it says: \(button(space).label)"
        )
    }

    func testShowsEverySpaceWithItsStateAndTextInGerman() async throws {
        try await start(.de)
        XCTAssertTrue(app.staticTexts["Mac verbunden"].exists)
        XCTAssertTrue(app.staticTexts["Mac mini"].exists)
        XCTAssertTrue(app.staticTexts["4 von 6 aktiv"].exists)
        // The leading agent's text, the number of agents; a blocked one without text
        // says what it waits for.
        XCTAssertEqual(button("billing").label, "billing, blockiert, May I run the database migration?, 2 Agents")
        XCTAssertEqual(button("payments").label, "payments, blockiert, wartet auf eine Erlaubnis")
        XCTAssertEqual(button("website").label, "website, arbeitet, Running the test suite")
        XCTAssertEqual(button("api").label, "api, bereit")
        XCTAssertEqual(button("blog").label, "blog, aus")
        XCTAssertEqual(button("sandbox").label, "sandbox, aus")

        // The device says what it is, so the Mac's menu can name it.
        guard case let .hello(version, _, _, _, device)? = await mac.hello() else {
            return XCTFail("the app did not say hello")
        }
        XCTAssertEqual(version, DeckProtocol.version)
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        XCTAssertEqual(device, isPhone ? DeckProtocol.devicePhone : DeckProtocol.devicePad)
    }

    func testFollowsTheLanguageTheMacAsksFor() async throws {
        try await start(.en)
        XCTAssertTrue(app.staticTexts["Mac connected"].exists)
        XCTAssertTrue(app.staticTexts["4 of 6 active"].exists)
        XCTAssertEqual(button("payments").label, "payments, blocked, waiting for permission")
        XCTAssertEqual(button("website").label, "website, working, Running the test suite")
        XCTAssertEqual(button("api").label, "api, ready")
        XCTAssertEqual(button("blog").label, "blog, off")
    }

    func testOneColumnOnAnUprightPhoneAndAGridElsewhere() async throws {
        try await start(.en)
        let first = button("billing").frame
        let second = button("payments").frame
        if UIDevice.current.userInterfaceIdiom == .phone, app.frame.height > app.frame.width {
            // One below the other, each nearly as wide as the screen.
            XCTAssertEqual(first.minX, second.minX, accuracy: 1)
            XCTAssertGreaterThan(second.minY, first.maxY - 1)
            XCTAssertGreaterThan(first.width, app.frame.width * 0.85)
        } else {
            // Side by side in the first row.
            XCTAssertEqual(first.minY, second.minY, accuracy: 1)
            XCTAssertGreaterThan(second.minX, first.maxX - 1)
        }
    }

    func testATapOnASpaceThatIsOffAsksTheMacToToggleIt() async throws {
        try await start(.de)
        button("blog").tap()
        guard case let .toggle(_, space, force)? = await mac.requests().first else {
            return XCTFail("no toggle arrived")
        }
        XCTAssertEqual(space, "blog")
        XCTAssertFalse(force)
        waitForLabel("blog", toContain: "wird geschaltet")

        // The Mac started it: the button follows the new state.
        var spaces = Self.spaces
        spaces[4].state = .idle
        spaces[4].agents = [Self.agent("idle")]
        await mac.show(spaces)
        waitForLabel("blog", toContain: "bereit")
        XCTAssertTrue(app.staticTexts["5 von 6 aktiv"].waitForExistence(timeout: Self.patience))
    }

    func testAWorkingSpaceAsksBeforeItStopsAndCanOnlyBeInterrupted() async throws {
        try await start(.de)
        button("website").tap()
        let alert = app.alerts.firstMatch
        try require(alert.waitForExistence(timeout: Self.patience), "no question before stopping a working space")
        XCTAssertTrue(alert.buttons[Wording.stopAnyway(.de)].exists)
        XCTAssertTrue(alert.buttons[Wording.cancel(.de)].exists)
        // Nothing was sent by the tap alone.
        let before = await mac.requests(within: 0.5)
        XCTAssertTrue(before.isEmpty)

        alert.buttons[Wording.interruptOnly(.de)].tap()
        guard case let .interrupt(_, space)? = await mac.requests().first else {
            return XCTFail("no interrupt arrived")
        }
        XCTAssertEqual(space, "website")
    }

    func testAFailedToggleIsShownInTheUsersLanguage() async throws {
        try await start(.de)
        button("sandbox").tap()
        guard case let .toggle(id, _, _)? = await mac.requests().first else {
            return XCTFail("no toggle arrived")
        }
        let problem = SpaceProblem(.noFreeShell, message: "no free shell tab in 'sandbox': every shell runs a program")
        await mac.answer(id, ok: false, message: problem.message, problem: problem)
        // The banner names the space the problem is about.
        let banner = app.staticTexts["sandbox: " + problem.text(.de)]
        XCTAssertTrue(banner.waitForExistence(timeout: Self.patience), "the reason was not shown")
        waitForLabel("sandbox", toContain: "aus")
    }

    func testALongPressOffersTheOtherAgentsAndTheActions() async throws {
        try await start(.de)
        button("blog").press(forDuration: 1.2)
        try require(app.buttons["Codex"].waitForExistence(timeout: Self.patience), "the menu did not open")
        XCTAssertTrue(app.buttons["Gemini"].exists)
        XCTAssertTrue(app.buttons["Tests"].exists)
        XCTAssertTrue(app.buttons["Dev server"].exists)
        // A space that is off has nothing to restart.
        XCTAssertFalse(app.buttons[Wording.restart(.de)].exists)

        app.buttons["Gemini"].tap()
        guard case let .start(_, space, name)? = await mac.requests().first else {
            return XCTFail("no start arrived")
        }
        XCTAssertEqual(space, "blog")
        XCTAssertEqual(name, "Gemini")
    }

    func testAnActionIsSentByItsName() async throws {
        try await start(.de)
        button("blog").press(forDuration: 1.2)
        try require(app.buttons["Tests"].waitForExistence(timeout: Self.patience), "the menu did not open")
        app.buttons["Tests"].tap()
        guard case let .action(id, space, name)? = await mac.requests().first else {
            return XCTFail("no action arrived")
        }
        XCTAssertEqual(space, "blog")
        XCTAssertEqual(name, "Tests")
        await mac.answer(id, ok: true, message: "ran 'Tests' for 'blog'")
        XCTAssertTrue(
            app.staticTexts["blog: " + Wording.actionDone("Tests", .de)].waitForExistence(timeout: Self.patience),
            "the note about the finished action did not appear"
        )
    }

    func testTheListOfAgentsShowsEachWithItsTabStateAndText() async throws {
        try await start(.de)
        // Only a space with more than one agent offers the list.
        button("billing").press(forDuration: 1.2)
        let entry = app.buttons[Wording.showAgents(.de)]
        try require(entry.waitForExistence(timeout: Self.patience), "the menu did not offer the agents")
        XCTAssertTrue(app.buttons[Wording.restart(.de)].exists)
        entry.tap()

        try require(app.staticTexts["codex"].waitForExistence(timeout: Self.patience), "the list did not open")
        XCTAssertTrue(app.staticTexts["claude-code"].exists)
        XCTAssertTrue(app.staticTexts["Tab 1"].exists)
        XCTAssertTrue(app.staticTexts["Tab 2"].exists)
        XCTAssertTrue(app.staticTexts["May I run the database migration?"].exists)
        XCTAssertTrue(app.staticTexts["arbeitet · 40 %"].exists)
        XCTAssertTrue(app.staticTexts["Writing tests"].exists)

        // The list follows the Mac while it is open.
        var spaces = Self.spaces
        spaces[0].agents[1] = Self.agent("idle", name: "codex", tab: 2)
        await mac.show(spaces)
        XCTAssertTrue(app.staticTexts["bereit"].waitForExistence(timeout: Self.patience))

        app.buttons[Wording.done(.de)].tap()
        XCTAssertTrue(button("billing").waitForExistence(timeout: Self.patience))
        XCTAssertFalse(app.staticTexts["codex"].exists)
    }

    func testSaysSoWhenTheMacIsGone() async throws {
        try await start(.de)
        await mac.disconnect()
        XCTAssertTrue(app.staticTexts["Mac nicht verbunden"].waitForExistence(timeout: Self.patience))
        // The last state stays visible.
        XCTAssertTrue(button("billing").exists)
    }
}
