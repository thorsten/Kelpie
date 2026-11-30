import AppIntents
import KelpieKit
import KelpieMacCore

// Actions for the Shortcuts app (SPEC.md 5.8). Their names and descriptions are read
// by the system at build time, so they are the one place where the two languages
// live in `Localizable.strings` instead of side by side in the code.

/// A space as the Shortcuts app sees it: one that Kelpie shows right now.
struct SpaceEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Space")
    static let defaultQuery = SpaceQuery()

    /// The space's name.
    let id: String
    /// The state in a word, in the app's language; empty for a space that is not there.
    let state: String

    var displayRepresentation: DisplayRepresentation {
        state.isEmpty
            ? DisplayRepresentation(title: "\(id)")
            : DisplayRepresentation(title: "\(id)", subtitle: "\(state)")
    }

    init(_ status: SpaceStatus, _ language: Language) {
        id = status.space
        state = status.stateLabel(language)
    }

    /// A space a saved shortcut names that is not in the list (any more). It stays
    /// choosable, and running the shortcut says what is wrong.
    init(missing name: String) {
        id = name
        state = ""
    }
}

struct SpaceQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [SpaceEntity] {
        let spaces = await AppModel.shared.spacesForIntents()
        let language = AppLanguage.current
        return identifiers.map { name in
            spaces.first { $0.space == name }.map { SpaceEntity($0, language) } ?? SpaceEntity(missing: name)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [SpaceEntity] {
        let language = AppLanguage.current
        return await AppModel.shared.spacesForIntents().map { SpaceEntity($0, language) }
    }
}

/// Why an action did nothing, in the app's language.
struct SpaceIntentError: Error, CustomLocalizedStringResourceConvertible {
    let text: String

    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

struct StartSpaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Space"
    static let description = IntentDescription(
        "Starts the agent of a space that is off. A space where an agent already runs is left as it is."
    )
    static let openAppWhenRun = false

    @Parameter(title: "Space")
    var space: SpaceEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$space)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let outcome = await AppModel.shared.store.start(space.id)
        guard outcome.ok else { throw SpaceIntentError(text: outcome.text(AppLanguage.current)) }
        return .result()
    }
}

struct StopSpaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Space"
    static let description = IntentDescription(
        "Stops the agents of a space that is ready. A space that works or waits for you is not stopped; a space that is off is left as it is."
    )
    static let openAppWhenRun = false

    @Parameter(title: "Space")
    var space: SpaceEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Stop \(\.$space)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let outcome = await AppModel.shared.store.stopIfIdle(space.id)
        guard outcome.ok else { throw SpaceIntentError(text: outcome.text(AppLanguage.current)) }
        return .result()
    }
}

/// The states to ask for.
enum SpaceStateChoice: String, AppEnum {
    case needsYou
    case working
    case ready
    case off
    case all

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "State")
    static let caseDisplayRepresentations: [SpaceStateChoice: DisplayRepresentation] = [
        .needsYou: "need me",
        .working: "are working",
        .ready: "are ready",
        .off: "are off",
        .all: "exist",
    ]

    func matches(_ state: SpaceState) -> Bool {
        switch self {
        case .needsYou: state == .blocked
        case .working: state == .busy
        case .ready: state == .idle
        case .off: state == .off
        case .all: true
        }
    }
}

struct FindSpacesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Spaces"
    static let description = IntentDescription(
        "Returns the spaces in a state, for example those that need you. Changes nothing."
    )
    static let openAppWhenRun = false

    @Parameter(title: "State", default: .needsYou)
    var state: SpaceStateChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Spaces that \(\.$state)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[SpaceEntity]> {
        let language = AppLanguage.current
        let found = await AppModel.shared.spacesForIntents()
            .filter { state.matches($0.state) }
            .map { SpaceEntity($0, language) }
        return .result(value: found)
    }
}

/// What Spotlight and Siri offer without a shortcut having been built.
struct KelpieShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindSpacesIntent(),
            phrases: ["Spaces that need me in \(.applicationName)"],
            shortTitle: "Spaces that need me",
            systemImageName: "exclamationmark.bubble"
        )
        AppShortcut(
            intent: StartSpaceIntent(),
            phrases: ["Start a space in \(.applicationName)"],
            shortTitle: "Start Space",
            systemImageName: "play"
        )
        AppShortcut(
            intent: StopSpaceIntent(),
            phrases: ["Stop a space in \(.applicationName)"],
            shortTitle: "Stop Space",
            systemImageName: "stop"
        )
    }
}
