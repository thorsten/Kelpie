import Foundation
import KelpieKit

extension SpaceProblem {
    /// What went wrong, for the errors Kelpie knows. Nil for any other error; its
    /// English description is then all there is.
    public init?(_ error: any Error) {
        let message = error.localizedDescription
        switch error {
        case let error as SpaceError:
            switch error {
            case .unknownSpace: self.init(.unknownSpace, message: message)
            case .busy: self.init(.busy, message: message)
            case .blocked: self.init(.blocked, message: message)
            case .inProgress: self.init(.inProgress, message: message)
            case .noFreeShell: self.init(.noFreeShell, message: message)
            case let .stillWorking(terminal, _):
                self.init(.stillWorking, message: message, terminal: terminal)
            case let .partial(_, problems):
                self.init(.partial, message: message, parts: problems)
            case let .notInterrupted(terminal, _):
                self.init(.notInterrupted, message: message, terminal: terminal)
            case .notRestarted: self.init(.restartNoPrompt, message: message)
            case let .unknownAction(_, action): self.init(.unknownAction, message: message, action: action)
            case let .actionRunning(_, running): self.init(.actionRunning, message: message, action: running)
            case let .unknownAgent(_, agent): self.init(.unknownAgent, message: message, action: agent)
            case let .alreadyRunning(_, agent): self.init(.alreadyRunning, message: message, action: agent)
            case let .notAllInterrupted(_, problems):
                self.init(.partialInterrupt, message: message, parts: problems)
            }
        case let error as HcError:
            switch error {
            case let .failed(_, _, kind, text):
                switch kind {
                case "blocked": self.init(.hcBlocked, message: message, detail: text)
                case "not_found": self.init(.hcNotFound, message: message, detail: text)
                default: self.init(.hcFailed, message: message, detail: text)
                }
            case let .notRunnable(path, _): self.init(.hcNotRunnable, message: message, detail: path)
            case let .timedOut(command, _): self.init(.hcTimeout, message: message, detail: command)
            case let .unexpectedOutput(command, _):
                self.init(.hcUnexpected, message: message, detail: command)
            }
        case let error as HookError:
            if let seconds = error.timeoutSeconds {
                self.init(.hookTimeout, message: message, command: error.command, detail: String(seconds))
            } else {
                self.init(.hookFailed, message: message, command: error.command, detail: error.reason)
            }
        case let SpacesConfigError.invalidFile(reason):
            self.init(.configInvalid, message: message, detail: reason)
        default:
            return nil
        }
    }
}
