import Foundation

public struct HookError: Error, Equatable, Sendable, LocalizedError {
    public var command: String
    public var reason: String
    /// Set when the hook was ended because it gave no result in this time.
    public var timeoutSeconds: Int?

    public init(command: String, reason: String, timeoutSeconds: Int? = nil) {
        self.command = command
        self.reason = reason
        self.timeoutSeconds = timeoutSeconds
    }

    public var errorDescription: String? { "hook '\(command)' failed: \(reason)" }
}

/// Runs the `up` and `down` hooks from spaces.json. Only text from that file is ever
/// passed in, never text from the iPad.
public protocol HookRunner: Sendable {
    func run(_ command: String, cwd: String?) async throws
}

#if os(macOS)
/// `/bin/zsh -lc <command>` in the working directory of the space.
public struct ShellHookRunner: HookRunner {
    public static let timeout: TimeInterval = 300

    public init() {}

    public func run(_ command: String, cwd: String?) async throws {
        let directory = cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        let output: ProcessOutput
        do {
            output = try await ProcessRunner.run(
                executable: URL(fileURLWithPath: "/bin/zsh"), arguments: ["-lc", command],
                currentDirectory: directory, timeout: Self.timeout
            )
        } catch {
            throw HookError(command: command, reason: error.localizedDescription)
        }
        if output.timedOut {
            throw HookError(
                command: command, reason: "no result within \(Int(Self.timeout)) s",
                timeoutSeconds: Int(Self.timeout)
            )
        }
        guard output.exitCode == 0 else {
            let text = String(decoding: output.stderr, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lastLine = text.split(whereSeparator: \.isNewline).last.map(String.init)
            throw HookError(command: command, reason: lastLine ?? "exit code \(output.exitCode)")
        }
    }
}
#endif
