import Foundation
import KelpieKit
import Observation

/// The Mac's end of the connections (SPEC.md 4): connects to every iPad and iPhone it
/// can reach, says hello, sends `status` on every change and as a heartbeat, and
/// answers `toggle`. Every device gets the same list and may ask for the same things.
@MainActor
@Observable
public final class DeckLink {
    public enum State: Sendable, Equatable {
        case stopped
        case searching
        case connected(peer: String?)
        /// Connected, but the app on the device speaks another protocol version;
        /// nothing is toggled.
        case versionMismatch(theirs: Int)
    }

    /// One connected device.
    public struct Peer: Sendable, Equatable, Identifiable {
        /// Tells the devices apart for as long as they are connected.
        public let id: String
        /// The device's name from its `hello`; nil until that arrived.
        public var name: String?
        /// What the device said it is (`DeckProtocol.devicePhone` or `devicePad`); nil
        /// from an app before 0.7.0.
        public var device: String?
        /// The device's protocol version when it differs from the Mac's.
        public var mismatchedVersion: Int?

        var state: State {
            mismatchedVersion.map { .versionMismatch(theirs: $0) } ?? .connected(peer: name)
        }
    }

    /// The connected devices, in the order in which they were reached.
    public private(set) var peers: [Peer] = []
    private var isRunning = false

    /// The state of the device reached first, for where one line has to say it all.
    public var state: State {
        guard isRunning else { return .stopped }
        return peers.first?.state ?? .searching
    }

    /// What the device reached first said it is.
    public var peerDevice: String? { peers.first?.device }

    public var isConnected: Bool { !peers.isEmpty }

    @ObservationIgnored private let store: SpaceStore
    @ObservationIgnored private let transport: any DeckTransport
    @ObservationIgnored private let hostName: String
    @ObservationIgnored private let retryInterval: Duration
    @ObservationIgnored private let heartbeatInterval: Duration
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let language: @MainActor () -> Language?
    /// The open connections by their key.
    @ObservationIgnored private var connections: [String: any DeckConnection] = [:]
    /// Which run of a key is the current one; a key can come back after a stop.
    @ObservationIgnored private var runs: [String: Int] = [:]
    @ObservationIgnored private var nextRun = 0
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
        isRunning = true
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // Also while a device is connected: another one may have been plugged in.
                let found = await self.transport.connectAll(except: Set(self.connections.keys))
                for endpoint in found {
                    if Task.isCancelled || self.connections[endpoint.key] != nil {
                        endpoint.connection.close()
                    } else {
                        self.run(endpoint)
                    }
                }
                try? await Task.sleep(for: self.retryInterval)
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        isRunning = false
        // Closing ends each connection's read loop, which then cleans up after itself.
        for connection in connections.values {
            connection.close()
        }
        connections = [:]
        runs = [:]
        peers = []
    }

    /// Serves one device until its connection ends, next to the others.
    private func run(_ endpoint: DeckEndpoint) {
        let key = endpoint.key
        let connection = endpoint.connection
        connections[key] = connection
        nextRun += 1
        let run = nextRun
        runs[key] = run
        peers.append(Peer(id: key))
        Task { [weak self] in
            await self?.serve(connection, key: key)
            connection.close()
            guard let self else { return }
            // Unless a new connection took the key meanwhile, after a stop and a start.
            if self.runs[key] == run {
                self.runs[key] = nil
                self.connections[key] = nil
                self.peers.removeAll { $0.id == key }
            }
        }
    }

    private var hello: DeckMessage {
        .hello(
            version: DeckProtocol.version, host: hostName, language: language(),
            can: [DeckProtocol.canInterrupt, DeckProtocol.canStopIdle, DeckProtocol.canRestart]
        )
    }

    /// Tells the connected devices the language again, after it was changed in the
    /// settings.
    public func languageChanged() {
        let hello = DeckCodec.encode(hello)
        for connection in connections.values {
            Task { try? await connection.send(hello) }
        }
    }

    /// Runs one connection until it ends.
    private func serve(_ connection: any DeckConnection, key: String) async {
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
                    handle(message, from: key, on: connection)
                }
            }
        } catch {
            // Falls through to closing; the device is looked for again.
        }
    }

    private func handle(_ message: DeckMessage, from key: String, on connection: any DeckConnection) {
        switch message {
        case let .hello(version, host, _, _, device):
            if let index = peers.firstIndex(where: { $0.id == key }) {
                peers[index].name = host
                peers[index].device = device
                peers[index].mismatchedVersion = version == DeckProtocol.version ? nil : version
            }
        case let .toggle(id, space, force):
            answer(id, from: key, on: connection) { [store] in await store.toggle(space, force: force) }
        case let .interrupt(id, space):
            answer(id, from: key, on: connection) { [store] in await store.interrupt(space) }
        case let .stopIdle(id, spaces):
            answer(id, from: key, on: connection) { [store] in await store.stopIdle(spaces) }
        case let .restart(id, space, force):
            answer(id, from: key, on: connection) { [store] in await store.restart(space, force: force) }
        case let .action(id, space, name):
            answer(id, from: key, on: connection) { [store] in await store.runAction(name, in: space) }
        case let .start(id, space, name):
            answer(id, from: key, on: connection) { [store] in await store.start(space, with: name) }
        case .status, .result:
            // Only the Mac sends these.
            break
        }
    }

    /// Does what the device asked for, if the two have said hello in the same protocol
    /// version, and sends the `result` to that device.
    private func answer(
        _ id: String, from key: String, on connection: any DeckConnection,
        with action: @escaping @MainActor () async -> ToggleOutcome
    ) {
        Task {
            let outcome: ToggleOutcome
            switch self.peers.first(where: { $0.id == key })?.state {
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
