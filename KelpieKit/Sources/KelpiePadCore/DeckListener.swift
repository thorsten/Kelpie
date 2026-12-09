import Foundation
import KelpieKit
import Network

/// Waits for the Mac on a TCP port that is bound to loopback only (SPEC.md 6 and 7),
/// so nothing on the Wi-Fi can reach it. usbmux delivers the Mac's connection locally.
///
/// The port is opened again when the system takes it away, which it does while the app
/// is suspended, and whenever `reopen()` is called.
public final class DeckListener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "kelpie.deck.listener")
    private let retryInterval: TimeInterval
    private let lock = NSLock()
    /// The port asked for; once a free port was picked for 0, that one.
    private var wantedPort: UInt16
    private var listener: NWListener?
    private var isStopped = false
    private var onConnection: (@Sendable (any DeckConnection) -> Void)?
    private var onProblem: (@Sendable (String?) -> Void)?

    /// Port 0 picks a free port (for tests); read `port` after `start()`.
    public init(port: UInt16 = DeckProtocol.port, retryInterval: TimeInterval = 2) throws {
        wantedPort = port
        self.retryInterval = retryInterval
        listener = try Self.makeListener(port: port)
    }

    private static func makeListener(port: UInt16) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any
        )
        return try NWListener(using: parameters)
    }

    public var port: UInt16? {
        lock.withLock { wantedPort == 0 ? nil : wantedPort }
    }

    /// Starts listening and hands every new connection, already open, to `onConnection`.
    /// Throws when the port cannot be opened now. Once it was open, a later loss is
    /// repaired without the caller: `onProblem` gets the reason while the port is
    /// closed, and nil when it is open again.
    public func start(
        onProblem: (@Sendable (String?) -> Void)? = nil,
        onConnection: @escaping @Sendable (any DeckConnection) -> Void
    ) async throws {
        let first = lock.withLock {
            self.onConnection = onConnection
            self.onProblem = onProblem
            return listener
        }
        guard let first else { throw DeckTransportError.closed }
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
            run(first, waiter: waiter)
        }
    }

    /// Runs one `NWListener`. `waiter` is the caller of `start()`, who learns how the
    /// first attempt went; a later listener has none and is replaced when it fails.
    private func run(_ listener: NWListener, waiter: CheckedContinuation<Void, any Error>?) {
        nonisolated(unsafe) var waiter = waiter
        listener.newConnectionHandler = { [weak self] connection in
            let deckConnection = NWDeckConnection(connection)
            Task {
                do {
                    try await deckConnection.start()
                    let handler = self?.lock.withLock { self?.onConnection }
                    guard let handler else { return deckConnection.close() }
                    handler(deckConnection)
                } catch {
                    deckConnection.close()
                }
            }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener else { return }
            switch state {
            case .ready:
                let problem = self.lock.withLock {
                    if let port = listener.port?.rawValue { self.wantedPort = port }
                    return self.onProblem
                }
                if let first = waiter {
                    waiter = nil
                    first.resume()
                } else {
                    problem?(nil)
                }
            case let .failed(error), let .waiting(error):
                if let first = waiter {
                    waiter = nil
                    self.lock.withLock { self.listener = nil }
                    listener.cancel()
                    first.resume(throwing: error)
                } else {
                    self.replace(listener, because: error.localizedDescription)
                }
            case .cancelled:
                waiter?.resume(throwing: DeckTransportError.closed)
                waiter = nil
            default:
                break
            }
        }
        listener.start(queue: queue)
    }

    /// Closes `old`, if it is still the current listener, and opens a new one on the
    /// same port after `delay`; again and again until that works.
    private func replace(_ old: NWListener?, because reason: String?, after delay: TimeInterval? = nil) {
        let problem: (@Sendable (String?) -> Void)? = lock.withLock {
            guard !isStopped, listener === old else { return nil }
            listener = nil
            return onProblem ?? { _ in }
        }
        // Nil: stopped, or somebody else replaced it already.
        guard let problem else { return }
        old?.cancel()
        if let reason { problem(reason) }
        queue.asyncAfter(deadline: .now() + (delay ?? retryInterval)) { [weak self] in
            guard let self else { return }
            do {
                let new: NWListener? = try self.lock.withLock {
                    guard !self.isStopped, self.listener == nil else { return nil }
                    let new = try Self.makeListener(port: self.wantedPort)
                    self.listener = new
                    return new
                }
                if let new { self.run(new, waiter: nil) }
            } catch {
                self.replace(nil, because: error.localizedDescription)
            }
        }
    }

    /// Opens the port anew. For when the app comes back from the background without a
    /// connection: the system may have closed the port meanwhile without saying so.
    /// Connections that are open stay.
    public func reopen() {
        let current = lock.withLock { listener }
        // None: a replacement is on its way already, or `start()` has not been called.
        guard let current else { return }
        replace(current, because: nil, after: 0)
    }

    public func stop() {
        let current = lock.withLock {
            isStopped = true
            defer { listener = nil }
            return listener
        }
        current?.cancel()
    }
}
