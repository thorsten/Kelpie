import Foundation
import Network

/// One open byte stream between the Mac and the iPad.
public protocol DeckConnection: Sendable {
    /// The bytes that arrive, in whatever pieces the stream delivers them. Ends when
    /// the other side closes, throws when the connection breaks. Read it only once.
    var incoming: AsyncThrowingStream<Data, any Error> { get }
    func send(_ data: Data) async throws
    func close()
}

/// A connection the Mac opened, with a key that tells the devices apart for as long as
/// the connection lasts.
public struct DeckEndpoint: Sendable {
    public let key: String
    public let connection: any DeckConnection

    public init(key: String, connection: any DeckConnection) {
        self.key = key
        self.connection = connection
    }
}

/// How the Mac reaches the iPad or iPhone: usbmux on a device, plain TCP for tests and
/// the simulator.
public protocol DeckTransport: Sendable {
    /// One attempt. Throws when the app on the device cannot be reached right now.
    func connect() async throws -> any DeckConnection
    /// A short name for the menu ("USB", "127.0.0.1:27042").
    var name: String { get }
    /// One attempt at every device that is not connected yet: `connected` holds the
    /// keys of the connections that are open. Returns the new connections, none when
    /// nothing new answered. A transport to a single place need not implement it.
    func connectAll(except connected: Set<String>) async -> [DeckEndpoint]
}

extension DeckTransport {
    /// A single place: connected or not, under the transport's name.
    public func connectAll(except connected: Set<String>) async -> [DeckEndpoint] {
        guard !connected.contains(name), let connection = try? await connect() else { return [] }
        return [DeckEndpoint(key: name, connection: connection)]
    }
}

public enum DeckTransportError: Error, Equatable, Sendable, LocalizedError {
    case notReachable(String)
    case closed

    public var errorDescription: String? {
        switch self {
        case let .notReachable(reason): "not reachable: \(reason)"
        case .closed: "the connection is closed"
        }
    }
}

/// A `DeckConnection` on top of `NWConnection`, used by the TCP transport and by the
/// iPad's listener.
public final class NWDeckConnection: DeckConnection, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "kelpie.deck.connection")
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    public let incoming: AsyncThrowingStream<Data, any Error>

    private let lock = NSLock()
    private var startWaiter: CheckedContinuation<Void, any Error>?
    private var isFinished = false

    public init(_ connection: NWConnection) {
        self.connection = connection
        (incoming, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
    }

    /// Opens the connection and returns once it is ready.
    public func start() async throws {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
            lock.withLock { startWaiter = waiter }
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.resumeStart(with: nil)
                    self.receive()
                case let .waiting(error), let .failed(error):
                    // `.waiting` is what a refused TCP connection reports; do not linger.
                    self.finish(DeckTransportError.notReachable(error.localizedDescription))
                case .cancelled:
                    self.finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    private func resumeStart(with error: (any Error)?) {
        let waiter = lock.withLock {
            defer { startWaiter = nil }
            return startWaiter
        }
        if let error { waiter?.resume(throwing: error) } else { waiter?.resume() }
    }

    private func finish(_ error: (any Error)?) {
        let alreadyFinished = lock.withLock {
            defer { isFinished = true }
            return isFinished
        }
        resumeStart(with: error ?? DeckTransportError.closed)
        guard !alreadyFinished else { return }
        continuation.finish(throwing: error)
        connection.cancel()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.continuation.yield(data) }
            if let error {
                self.finish(error)
            } else if isComplete {
                self.finish(nil)
            } else {
                self.receive()
            }
        }
    }

    public func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { waiter.resume(throwing: error) } else { waiter.resume() }
            })
        }
    }

    public func close() {
        finish(nil)
    }
}

/// Plain TCP to a port on this machine: the iPad simulator shares the Mac's loopback.
public struct TCPDeckTransport: DeckTransport {
    public let port: UInt16

    public init(port: UInt16 = DeckProtocol.port) {
        self.port = port
    }

    public var name: String { "127.0.0.1:\(port)" }

    public func connect() async throws -> any DeckConnection {
        guard let port = NWEndpoint.Port(rawValue: port) else {
            throw DeckTransportError.notReachable("invalid port")
        }
        let connection = NWDeckConnection(NWConnection(host: .ipv4(.loopback), port: port, using: .tcp))
        try await connection.start()
        return connection
    }
}
