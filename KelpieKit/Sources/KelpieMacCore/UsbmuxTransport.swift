import Foundation
import KelpieKit

/// The tunnel to the iPad: a usbmuxd socket after a successful `Connect`.
final class UsbmuxTunnel: DeckConnection, @unchecked Sendable {
    let incoming: AsyncThrowingStream<Data, any Error>
    private let socket: UnixSocket
    private let writeQueue = DispatchQueue(label: "kelpie.usbmux.write")

    init(socket: UnixSocket) {
        self.socket = socket
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        incoming = stream
        Thread.detachNewThread {
            do {
                while let chunk = try socket.readSome() { continuation.yield(chunk) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            // The descriptor is released when the last reference to the socket goes,
            // so a late write can never hit a descriptor that was reused meanwhile.
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
            writeQueue.async { [socket] in
                do {
                    try socket.write(data)
                    waiter.resume()
                } catch {
                    waiter.resume(throwing: error)
                }
            }
        }
    }

    func close() {
        // Ends the read loop above and makes further writes fail.
        socket.shutdown()
    }
}

/// A direct client for the usbmuxd service of macOS (SPEC.md 5.5), without `iproxy`.
/// One socket stays in `Listen` mode and reports devices; every connection to the
/// iPad goes over a socket of its own.
public final class UsbmuxTransport: DeckTransport, @unchecked Sendable {
    private let socketPath: String
    private let port: UInt16
    private let retrySeconds: TimeInterval
    private let lock = NSLock()
    private var devices: [Int: UsbmuxDevice] = [:]
    private var listenSocket: UnixSocket?
    private var isListening = false
    private var isStopped = false
    private var nextTag: UInt32 = 1

    public init(socketPath: String = UsbmuxProtocol.socketPath, port: UInt16 = DeckProtocol.port, retrySeconds: TimeInterval = 2) {
        self.socketPath = socketPath
        self.port = port
        self.retrySeconds = retrySeconds
    }

    public var name: String { "USB" }

    /// The devices attached over USB right now. Wi-Fi sync devices are never listed.
    public var attachedDevices: [UsbmuxDevice] {
        lock.withLock { devices.values.sorted { $0.id < $1.id } }
    }

    private func tag() -> UInt32 {
        lock.withLock {
            defer { nextTag &+= 1 }
            return nextTag
        }
    }

    /// Starts following `Attached` and `Detached`. Called by the first `connect()`.
    public func startListening() {
        let shouldStart = lock.withLock {
            defer { isListening = true }
            return !isListening && !isStopped
        }
        guard shouldStart else { return }
        Thread.detachNewThread { [weak self] in
            while let self, !self.lock.withLock({ self.isStopped }) {
                self.listenOnce()
                self.lock.withLock { self.devices.removeAll() }
                Thread.sleep(forTimeInterval: self.retrySeconds)
            }
        }
    }

    /// One `Listen` session, until usbmuxd closes the socket or sends nonsense.
    private func listenOnce() {
        guard let socket = try? UnixSocket(path: socketPath) else { return }
        lock.withLock { listenSocket = socket }
        defer {
            lock.withLock { listenSocket = nil }
            socket.close()
        }
        do {
            let tag = tag()
            try socket.send(UsbmuxProtocol.listen(), tag: tag)
            let first = try socket.receive()
            guard first.reply == .result(0), first.header.tag == tag else { return }
            while true {
                switch try socket.receive().reply {
                case let .attached(device):
                    // USB only: a device that is merely on the same Wi-Fi is ignored.
                    if device.isUSB { lock.withLock { devices[device.id] = device } }
                case let .detached(id):
                    lock.withLock { devices[id] = nil }
                case .result, .other:
                    break
                }
            }
        } catch {
            return
        }
    }

    public func stop() {
        let socket = lock.withLock {
            isStopped = true
            return listenSocket
        }
        socket?.shutdown()
    }

    public func connect() async throws -> any DeckConnection {
        startListening()
        let candidates = attachedDevices
        guard !candidates.isEmpty else {
            throw DeckTransportError.notReachable("no iPad attached over USB")
        }
        return try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<any DeckConnection, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                var lastError: any Error = DeckTransportError.notReachable("no iPad attached over USB")
                for device in candidates {
                    do {
                        waiter.resume(returning: try self.openTunnel(to: device))
                        return
                    } catch {
                        if error as? UsbmuxError == .refused(2) {
                            self.lock.withLock { self.devices[device.id] = nil }
                        }
                        lastError = error
                    }
                }
                waiter.resume(throwing: lastError)
            }
        }
    }

    /// A device's key: its usbmux device id.
    static func key(_ device: UsbmuxDevice) -> String { "USB:\(device.id)" }

    /// Tries every attached device that has no connection yet.
    public func connectAll(except connected: Set<String>) async -> [DeckEndpoint] {
        startListening()
        let candidates = attachedDevices.filter { !connected.contains(Self.key($0)) }
        guard !candidates.isEmpty else { return [] }
        return await withCheckedContinuation { (waiter: CheckedContinuation<[DeckEndpoint], Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                var found: [DeckEndpoint] = []
                for device in candidates {
                    do {
                        found.append(DeckEndpoint(key: Self.key(device), connection: try self.openTunnel(to: device)))
                    } catch {
                        if error as? UsbmuxError == .refused(2) {
                            self.lock.withLock { self.devices[device.id] = nil }
                        }
                    }
                }
                waiter.resume(returning: found)
            }
        }
    }

    /// `Connect` on a new socket; with result 0 that socket is the stream to the iPad.
    private func openTunnel(to device: UsbmuxDevice) throws -> UsbmuxTunnel {
        let socket = try UnixSocket(path: socketPath)
        do {
            socket.setReadTimeout(5)
            let tag = tag()
            try socket.send(UsbmuxProtocol.connect(deviceID: device.id, port: port), tag: tag)
            let answer = try socket.receive()
            guard case let .result(number) = answer.reply, answer.header.tag == tag else {
                throw UsbmuxError.malformed("no Result for Connect")
            }
            guard number == 0 else { throw UsbmuxError.refused(number) }
            socket.setReadTimeout(0)
            return UsbmuxTunnel(socket: socket)
        } catch {
            socket.close()
            throw error
        }
    }
}

/// USB and, when enabled, the simulator on this Mac, side by side.
public struct CombinedTransport: DeckTransport {
    private let primary: any DeckTransport
    private let secondary: any DeckTransport
    private let useSecondary: @Sendable () -> Bool

    public init(primary: any DeckTransport, secondary: any DeckTransport, useSecondary: @escaping @Sendable () -> Bool) {
        self.primary = primary
        self.secondary = secondary
        self.useSecondary = useSecondary
    }

    public var name: String { primary.name }

    /// One connection: the primary's, else the secondary's when enabled.
    public func connect() async throws -> any DeckConnection {
        do {
            return try await primary.connect()
        } catch {
            guard useSecondary() else { throw error }
            return try await secondary.connect()
        }
    }

    public func connectAll(except connected: Set<String>) async -> [DeckEndpoint] {
        var found = await primary.connectAll(except: connected)
        if useSecondary() {
            found += await secondary.connectAll(except: connected)
        }
        return found
    }
}
