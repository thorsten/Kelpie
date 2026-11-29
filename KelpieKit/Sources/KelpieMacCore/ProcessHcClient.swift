#if os(macOS)
import Foundation
import KelpieKit

/// Talks to the real `hc` through `Process` with an argument array.
public struct ProcessHcClient: HcClient {
    /// Resolved on every call, so a changed setting applies at once.
    private let path: @Sendable () -> String

    /// Seconds `hc wait` watches before it checks in with `ended: false`.
    public static let waitSeconds = 30
    /// `hc send` holds back for a person's draft for up to 60 s (docs/findings.md).
    static let sendTimeout: TimeInterval = 90
    static let quickTimeout: TimeInterval = 20

    public init(path: @escaping @Sendable () -> String) {
        self.path = path
    }

    private struct ErrorEnvelope: Decodable {
        struct Body: Decodable {
            var kind: String?
            var message: String?
        }
        var error: Body
    }

    private func run(_ arguments: [String], timeout: TimeInterval) async throws -> Data {
        let path = path()
        let command = arguments.first ?? ""
        var environment = ProcessInfo.processInfo.environment
        // Kelpie is not a terminal of hc. With this variable set (the app was started
        // from inside a Herdr tab), hc wraps every sent text in <hc from="…">…</hc>,
        // which a shell cannot run (docs/findings.md, point 6).
        environment.removeValue(forKey: "HC_TERMINAL_ID")
        let output: ProcessOutput
        do {
            output = try await ProcessRunner.run(
                executable: URL(fileURLWithPath: path), arguments: arguments,
                environment: environment, timeout: timeout
            )
        } catch {
            throw HcError.notRunnable(path: path, reason: error.localizedDescription)
        }
        if output.timedOut {
            throw HcError.timedOut(command: command, seconds: Int(timeout))
        }
        guard output.exitCode == 0 else {
            let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: output.stderr)
            let text = String(decoding: output.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw HcError.failed(
                command: command, exitCode: output.exitCode, kind: envelope?.error.kind,
                message: envelope?.error.message ?? (text.isEmpty ? "no error output" : text)
            )
        }
        return output.stdout
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data, command: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw HcError.unexpectedOutput(command: command, reason: String(describing: error))
        }
    }

    public func version() async throws -> String {
        let data = try await run(["--version"], timeout: Self.quickTimeout)
        let text = String(decoding: data, as: UTF8.self)
        guard let version = HcVersion.parse(text) else {
            throw HcError.unexpectedOutput(command: "--version", reason: "no version in \"\(text.prefix(80))\"")
        }
        return version
    }

    public func listTerminals() async throws -> [HcTerminal] {
        let data = try await run(["ls", "--json"], timeout: Self.quickTimeout)
        do {
            return try HcListParser.terminals(from: data)
        } catch {
            throw HcError.unexpectedOutput(command: "ls", reason: String(describing: error))
        }
    }

    public func get(_ terminal: String) async throws -> HcTerminalDetail {
        let data = try await run(["get", "--json", "--", terminal], timeout: Self.quickTimeout)
        return try decode(HcTerminalDetail.self, data, command: "get")
    }

    public func send(_ terminal: String, text: String) async throws {
        // `--` keeps a text that starts with a dash from being read as an option.
        _ = try await run(["send", "--json", "--", terminal, text], timeout: Self.sendTimeout)
    }

    public func interrupt(_ terminal: String) async throws -> HcInterruptResult {
        let data = try await run(["interrupt", "--json", "--", terminal], timeout: Self.quickTimeout)
        return try decode(HcInterruptResult.self, data, command: "interrupt")
    }

    public func wait(_ terminal: String) async throws -> HcWaitResult {
        let data = try await run(
            ["wait", "--json", "--timeout", String(Self.waitSeconds), "--", terminal],
            timeout: TimeInterval(Self.waitSeconds) + Self.quickTimeout
        )
        return try decode(HcWaitResult.self, data, command: "wait")
    }

    /// The result of `command -v hc` in the user's login shell, for the first launch.
    public static func locateHc() async -> String? {
        for flags in ["-lic", "-lc"] {
            let output = try? await ProcessRunner.run(
                executable: URL(fileURLWithPath: "/bin/zsh"), arguments: [flags, "command -v hc"],
                timeout: 10
            )
            guard let output, output.exitCode == 0 else { continue }
            let lines = String(decoding: output.stdout, as: UTF8.self).split(whereSeparator: \.isNewline)
            if let path = lines.last(where: { $0.hasPrefix("/") }),
               FileManager.default.isExecutableFile(atPath: String(path)) {
                return String(path)
            }
        }
        return nil
    }
}
#endif
