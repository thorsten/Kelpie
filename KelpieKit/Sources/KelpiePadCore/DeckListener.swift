import Foundation
import KelpieKit
import Network

/// Waits for the Mac on a TCP port that is bound to loopback only (SPEC.md 6 and 7),
/// so nothing on the Wi-Fi can reach it. usbmux delivers the Mac's connection locally.
public final class DeckListener: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "kelpie.deck.listener")

    /// Port 0 picks a free port (for tests); read `port` after `start()`.
    public init(port: UInt16 = DeckProtocol.port) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any
        )
        listener = try NWListener(using: parameters)
    }

    public var port: UInt16? { listener.port?.rawValue }

    /// Starts listening and hands every new connection, already open, to `onConnection`.
    public func start(onConnection: @escaping @Sendable (any DeckConnection) -> Void) async throws {
        listener.newConnectionHandler = { connection in
            let deckConnection = NWDeckConnection(connection)
            Task {
                do {
                    try await deckConnection.start()
                    onConnection(deckConnection)
                } catch {
                    deckConnection.close()
                }
            }
        }
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
            nonisolated(unsafe) var waiter: CheckedContinuation<Void, any Error>? = waiter
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    waiter?.resume()
                    waiter = nil
                case let .failed(error), let .waiting(error):
                    waiter?.resume(throwing: error)
                    waiter = nil
                case .cancelled:
                    waiter?.resume(throwing: DeckTransportError.closed)
                    waiter = nil
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    public func stop() {
        listener.cancel()
    }
}
