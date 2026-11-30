import Foundation
import KelpieKit
import XCTest

/// Plays the Mac to the app under test: connects to its port on loopback, says hello,
/// sends `status` as a heartbeat and keeps what the app sends.
actor FakeMac {
    private let connection: any DeckConnection
    private var spaces: [SpaceStatus]
    private var heard: [DeckMessage] = []
    private var heartbeat: Task<Void, Never>?
    private var reader: Task<Void, Never>?

    /// A port nobody listens on right now.
    static func freePort() -> UInt16 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                _ = bind(descriptor, generic, length)
                _ = getsockname(descriptor, generic, &length)
            }
        }
        return UInt16(bigEndian: address.sin_port)
    }

    /// Connects once the app listens, and greets it in the given language.
    init(port: UInt16, language: Language, spaces: [SpaceStatus]) async throws {
        self.spaces = spaces
        let transport = TCPDeckTransport(port: port)
        var found: (any DeckConnection)?
        for _ in 0..<300 {
            if let connection = try? await transport.connect() {
                found = connection
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        connection = try XCTUnwrap(found, "the app does not listen on port \(port)")
        try await connection.send(DeckCodec.encode(.hello(
            version: DeckProtocol.version, host: "Mac mini", language: language,
            can: [DeckProtocol.canInterrupt, DeckProtocol.canStopIdle, DeckProtocol.canRestart]
        )))
        try await connection.send(DeckCodec.encode(.status(spaces: spaces, now: Self.now)))
    }

    private static var now: Int { Int(Date().timeIntervalSince1970) }

    /// Starts the heartbeat and the reading. Separate from `init`, which cannot hand
    /// the actor to a task before it is complete.
    func start() {
        let connection = connection
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                try? await connection.send(DeckCodec.encode(.status(spaces: await self.spaces, now: Self.now)))
            }
        }
        reader = Task { [weak self] in
            var framer = LineFramer()
            do {
                for try await chunk in connection.incoming {
                    for message in try framer.messages(from: chunk) {
                        await self?.note(message)
                    }
                }
            } catch {
                // The test ends, or it fails for what is missing.
            }
        }
    }

    private func note(_ message: DeckMessage) {
        heard.append(message)
    }

    /// Shows the app a new list at once.
    func show(_ spaces: [SpaceStatus]) async {
        self.spaces = spaces
        try? await connection.send(DeckCodec.encode(.status(spaces: spaces, now: Self.now)))
    }

    func answer(_ id: String, ok: Bool, message: String, problem: SpaceProblem? = nil) async {
        try? await connection.send(DeckCodec.encode(.result(id: id, ok: ok, message: message, problem: problem)))
    }

    /// What the app sent besides its hello, waiting until there is something.
    func requests(within seconds: Double = 30) async -> [DeckMessage] {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            let found = heard.filter { if case .hello = $0 { false } else { true } }
            if !found.isEmpty { return found }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return []
    }

    /// The device's own hello, once it arrived.
    func hello(within seconds: Double = 30) async -> DeckMessage? {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let hello = heard.first(where: { if case .hello = $0 { true } else { false } }) { return hello }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Pulls the cable.
    func disconnect() {
        heartbeat?.cancel()
        reader?.cancel()
        connection.close()
    }
}
