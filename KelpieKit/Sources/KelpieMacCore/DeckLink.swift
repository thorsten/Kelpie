import Foundation
import KelpieKit
import Observation

/// The Mac's end of the connection (SPEC.md 4): connects to the iPad, says hello,
/// sends `status` on every change and as a heartbeat, and answers `toggle`.
@MainActor
@Observable
public final class DeckLink {
    public enum State: Sendable, Equatable {
        case stopped
        case searching
        case connected(peer: String?)
        /// Connected, but the iPad app speaks another protocol version; nothing is toggled.
        case versionMismatch(theirs: Int)
    }

    public private(set) var state: State = .stopped
    /// What the connected device said it is (`DeckProtocol.devicePhone` or `devicePad`);
    /// nil without a connection and from an app before 0.7.0.
    public private(set) var peerDevice: String?

    public var isConnected: Bool {
        switch state {
        case .connected, .versionMismatch: true
        case .stopped, .searching: false
        }
    }

    @ObservationIgnored private let store: SpaceStore
    @ObservationIgnored private let transport: any DeckTransport
    @ObservationIgnored private let hostName: String
    @ObservationIgnored private let retryInterval: Duration
    @ObservationIgnored private let heartbeatInterval: Duration
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let language: @MainActor () -> Language?
    @ObservationIgnored private var current: (any DeckConnection)?
    @ObservationIgnored private let now: @Sendable () -> Date

    public init(
        store: SpaceStore, transport: any DeckTransport, hostName: String,
        retryInterval: Duration = .seconds(2),
        heartbeatInterval: Duration = DeckProtocol.heartbeatInterval,
        language: @escaping @MainActor () -> Language? = { nil },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.now = now
        self.language = language
        self.store = store
        self.transport = transport
        self.hostName = hostName
        self.retryInterval = retryInterval
        self.heartbeatInterval = heartbeatInterval
    }

    public func start() {
        guard task == nil else { return }
        state = .searching
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let connection = try? await self.transport.connect() {
                    await self.serve(connection)
                    connection.close()
                    if !Task.isCancelled { self.state = .searching }
                }
                try? await Task.sleep(for: self.retryInterval)
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        state = .stopped
    }

    private var hello: DeckMessage {
        .hello(
            version: DeckProtocol.version, host: hostName, language: language(),
            can: [DeckProtocol.canInterrupt, DeckProtocol.canStopIdle, DeckProtocol.canRestart]
        )
    }

    /// Tells a connected iPad the language again, after it was changed in the settings.
    public func languageChanged() {
        guard let current else { return }
        let hello = hello
        Task { try? await current.send(DeckCodec.encode(hello)) }
    }

    /// Runs one connection until it ends.
    private func serve(_ connection: any DeckConnection) async {
        state = .connected(peer: nil)
        peerDevice = nil
        current = connection
        defer {
            current = nil
            peerDevice = nil
        }
        // Every `status` carries the Mac's time, which the spaces' `since` refer to.
        let now = now
        let status: @Sendable ([SpaceStatus]) -> Data = { spaces in
            DeckCodec.encode(.status(spaces: spaces, now: Int(now().timeIntervalSince1970)))
        }
        let observer = store.observe { spaces in
            Task { try? await connection.send(status(spaces)) }
        }
        defer { store.removeObserver(observer) }

        let heartbeat = Task { [store, heartbeatInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: heartbeatInterval)
                if Task.isCancelled { return }
                do {
                    try await connection.send(status(store.spaces))
                } catch {
                    // A dead connection: closing it ends the read loop below.
                    connection.close()
                    return
                }
            }
        }
        defer { heartbeat.cancel() }

        do {
            try await connection.send(DeckCodec.encode(hello))
            try await connection.send(status(store.spaces))
            var framer = LineFramer()
            for try await chunk in connection.incoming {
                // Oversized lines and invalid JSON throw and thereby close the connection.
                for message in try framer.messages(from: chunk) {
                    handle(message, on: connection)
                }
            }
        } catch {
            // Falls through to closing; the caller goes back to searching.
        }
    }

    private func handle(_ message: DeckMessage, on connection: any DeckConnection) {
        switch message {
        case let .hello(version, host, _, _, device):
            peerDevice = device
            state = version == DeckProtocol.version ? .connected(peer: host) : .versionMismatch(theirs: version)
        case let .toggle(id, space, force):
            answer(id, on: connection) { [store] in await store.toggle(space, force: force) }
        case let .interrupt(id, space):
            answer(id, on: connection) { [store] in await store.interrupt(space) }
        case let .stopIdle(id, spaces):
            answer(id, on: connection) { [store] in await store.stopIdle(spaces) }
        case let .restart(id, space, force):
            answer(id, on: connection) { [store] in await store.restart(space, force: force) }
        case let .action(id, space, name):
            answer(id, on: connection) { [store] in await store.runAction(name, in: space) }
        case .status, .result:
            // Only the Mac sends these.
            break
        }
    }

    /// Does what the iPad asked for, if the two have said hello in the same protocol
    /// version, and sends the `result`.
    private func answer(
        _ id: String, on connection: any DeckConnection,
        with action: @escaping @MainActor () async -> ToggleOutcome
    ) {
        Task {
            let outcome: ToggleOutcome
            switch self.state {
            case .connected(peer: .some):
                outcome = await action()
            case let .versionMismatch(theirs):
                outcome = ToggleOutcome(SpaceProblem(
                    .versionMismatch,
                    message: "protocol version mismatch: Mac \(DeckProtocol.version), iPad \(theirs)"
                ))
            default:
                outcome = ToggleOutcome(SpaceProblem(.noHello, message: "the iPad has not said hello yet"))
            }
            try? await connection.send(DeckCodec.encode(.result(
                id: id, ok: outcome.ok, message: outcome.message, problem: outcome.problem
            )))
        }
    }
}
