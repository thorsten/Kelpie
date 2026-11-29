import Foundation

public struct HookError: Error, Equatable, Sendable, LocalizedError {
    public var command: String
    public var reason: String
    /// Set when the hook was ended because it gave no result in this time.
    public var timeoutSeconds: Int?
    /// The last lines the hook printed, oldest first. Shown in the Mac menu only; they
    /// do not cross the cable.
    public var output: [String]

    public init(command: String, reason: String, timeoutSeconds: Int? = nil, output: [String] = []) {
        self.command = command
        self.reason = reason
        self.timeoutSeconds = timeoutSeconds
        self.output = output
    }

    public static let outputLines = 10
    public static let outputLineLength = 200

    /// The end of what a hook printed: its error output, or its standard output when
    /// it wrote no errors. Empty lines are dropped and long lines cut.
    public static func lastLines(stdout: Data, stderr: Data) -> [String] {
        func lines(_ data: Data) -> [String] {
            String(decoding: data, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        let errors = lines(stderr)
        return (errors.isEmpty ? lines(stdout) : errors).suffix(outputLines).map {
            $0.count > outputLineLength ? $0.prefix(outputLineLength - 1) + "…" : $0
        }
    }

    public var errorDescription: String? { "hook '\(command)' failed: \(reason)" }
}

/// A hook that failed during a toggle, kept for the Mac menu until the space is toggled
/// with success or the note is dismissed.
public struct HookFailure: Sendable, Equatable, Identifiable {
    public var space: String
    public var command: String
    /// What it printed last, oldest line first; may be empty.
    public var output: [String]
    public var date: Date

    public var id: String { space }

    public init(space: String, command: String, output: [String], date: Date) {
        self.space = space
        self.command = command
        self.output = output
        self.date = date
    }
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
        let printed = HookError.lastLines(stdout: output.stdout, stderr: output.stderr)
        if output.timedOut {
            throw HookError(
                command: command, reason: "no result within \(Int(Self.timeout)) s",
                timeoutSeconds: Int(Self.timeout), output: printed
            )
        }
        guard output.exitCode == 0 else {
            let text = String(decoding: output.stderr, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lastLine = text.split(whereSeparator: \.isNewline).last.map(String.init)
            throw HookError(
                command: command, reason: lastLine ?? "exit code \(output.exitCode)", output: printed
            )
        }
    }
}
#endif
