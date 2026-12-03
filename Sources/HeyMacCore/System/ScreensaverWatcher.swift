import Foundation

public protocol LockStateChecking {
    func isLocked() -> Bool?
}

public protocol PasswordTyping {
    /// Returns false if the lock ceases to be active before the sequence completes.
    func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool
}

public enum ScreensaverWatcherError: Error, Equatable {
    case lockStateChangedBeforeTyping
    case lockStateUnknown
}

public enum PasswordSubmissionResult: Equatable {
    case submitted
    case alreadyAttempted
    case lockEpisodeChanged
    case lockStateUnknown
    case cancelled
}

public final class ScreensaverWatcher {
    private let lockChecker: LockStateChecking
    private let typist: PasswordTyping
    private let wakeDisplay: () -> Void

    public init(lockChecker: LockStateChecking, typist: PasswordTyping, wakeDisplay: @escaping () -> Void = {}) {
        self.lockChecker = lockChecker
        self.typist = typist
        self.wakeDisplay = wakeDisplay
    }

    /// The caller must only invoke this after already confirming a live face match.
    /// This method's sole responsibility is the safety-critical re-check: the screen
    /// must be confirmed locked immediately before typing, both before and after
    /// waking the display, since the lock state can change at any point.
    @discardableResult
    public func attemptUnlock(
        password: String, submit: ((String) throws -> PasswordSubmissionResult)? = nil
    ) throws -> PasswordSubmissionResult {
        switch lockChecker.isLocked() {
        case .some(true):
            break
        case .some(false):
            throw ScreensaverWatcherError.lockStateChangedBeforeTyping
        case .none:
            throw ScreensaverWatcherError.lockStateUnknown
        }

        wakeDisplay()

        switch lockChecker.isLocked() {
        case .some(true):
            break
        case .some(false):
            throw ScreensaverWatcherError.lockStateChangedBeforeTyping
        case .none:
            throw ScreensaverWatcherError.lockStateUnknown
        }

        if let submit {
            return try submit(password)
        } else {
            let completed = try typist.typeAndReturn(password, shouldContinue: { self.lockChecker.isLocked() == true })
            return completed ? .submitted : .cancelled
        }
    }
}
