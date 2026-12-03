import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import HeyMacCore

/// Everything the unlocker needs from the system, injectable for tests.
public struct LockScreenEnvironment {
    public var isLocked: () -> Bool?
    public var displayIsAwake: () -> Bool
    public var accessibilityTrusted: () -> Bool
    public var loadPassword: () throws -> String
    public var wakeDisplay: () -> Void
    public var sleep: (TimeInterval) -> Void
    public var nowNanoseconds: () -> UInt64
    public var currentWiFiNetwork: () -> WiFiNetworkIdentity?

    public init(
        isLocked: @escaping () -> Bool?, displayIsAwake: @escaping () -> Bool, accessibilityTrusted: @escaping () -> Bool,
        loadPassword: @escaping () throws -> String, wakeDisplay: @escaping () -> Void,
        sleep: @escaping (TimeInterval) -> Void,
        nowNanoseconds: @escaping () -> UInt64 = { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) },
        currentWiFiNetwork: @escaping () -> WiFiNetworkIdentity? = { WiFiNetworkAccess.currentNetwork() }
    ) {
        self.isLocked = isLocked
        self.displayIsAwake = displayIsAwake
        self.accessibilityTrusted = accessibilityTrusted
        self.loadPassword = loadPassword
        self.wakeDisplay = wakeDisplay
        self.sleep = sleep
        self.nowNanoseconds = nowNanoseconds
        self.currentWiFiNetwork = currentWiFiNetwork
    }

    public static func live(store: SecureStore) -> LockScreenEnvironment {
        LockScreenEnvironment(
            isLocked: { isScreenLocked() },
            displayIsAwake: { CGDisplayIsAsleep(CGMainDisplayID()) == 0 },
            accessibilityTrusted: { AXIsProcessTrusted() },
            loadPassword: {
                guard let text = String(data: try store.load(StoredItems.loginPassword), encoding: .utf8) else {
                    throw SecureStoreError.decryptionFailed
                }
                return text
            },
            wakeDisplay: {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
                task.arguments = ["-u", "-t", "1"]
                try? task.run()
            },
            sleep: { Thread.sleep(forTimeInterval: $0) }
        )
    }
}

public enum LockScreenTick: Equatable {
    case notLocked
    case alreadyAttempted
    case blocked(String)
    case displayAsleep
    case noMatch
    case typingFailed(String)
    case unlocked
    case passwordRejected
    case retriesExhausted
}

/// While the screen is locked and the display is on, looks for the enrolled face and
/// types the stored password — at most once per lock episode. If the screen is still
/// locked afterwards the password attempt is treated as unconfirmed. Auto-typing remains
/// off for that lock episode, then becomes available again after the Mac is confirmed
/// unlocked and a future lock begins.
public final class LockScreenUnlocker: @unchecked Sendable {
    static let unlockConfirmationDelay: TimeInterval = 5
    static let unlockPollInterval: TimeInterval = 0.15
    static let pollInterval: TimeInterval = 0.25
    static let noMatchCooldown: TimeInterval = 3.5
    static let noFaceCooldown: TimeInterval = 1
    static let scanWindow: TimeInterval = 6
    static let maxScansPerEpisode = 2
    private static let wifiRestrictionBlockReason = "Wi-Fi network is not allowed or unavailable"

    private let matcher: FaceMatching
    private let typist: PasswordTyping
    private let settings: EngineSettings
    private let environment: LockScreenEnvironment
    private let onEvent: (EngineEvent) -> Void
    private let stateLock = NSLock()
    private var running = false
    private var stopRequested = false
    private var scansThisEpisode = 0
    private var gracePeriodElapsedThisEpisode = false
    private var observedEpisodeGeneration: UInt64?
    private var lastReportedProblem: String?

    public init(
        matcher: FaceMatching, typist: PasswordTyping, settings: EngineSettings,
        environment: LockScreenEnvironment, onEvent: @escaping (EngineEvent) -> Void
    ) {
        self.matcher = matcher
        self.typist = typist
        self.settings = settings
        self.environment = environment
        self.onEvent = onEvent
    }

    public func start() {
        let shouldStart = stateLock.withLock { () -> Bool in
            guard !running else { return false }
            running = true
            stopRequested = false
            return true
        }
        guard shouldStart else { return }
        Thread.detachNewThread { [self] in
            while !isStopRequested {
                tick()
                environment.sleep(Self.pollInterval)
            }
            stateLock.withLock { running = false }
        }
    }

    public func stop() {
        stateLock.withLock { stopRequested = true }
    }

    private var isStopRequested: Bool { stateLock.withLock { stopRequested } }

    @discardableResult
    func tick() -> LockScreenTick {
        let initialObservation = settings.observeLockScreenState(isLocked: environment.isLocked, nowNanoseconds: environment.nowNanoseconds)
        switch initialObservation.isLocked {
        case .some(true):
            break
        case .some(false):
            synchronizeLocalEpisode(to: initialObservation.generation)
            return .notLocked
        case .none:
            return .blocked("lock state unknown")
        }
        let episodeGeneration = initialObservation.generation
        synchronizeLocalEpisode(to: episodeGeneration)
        if settings.lockScreenPasswordAttemptedThisEpisode { return .alreadyAttempted }
        if stateLock.withLock({ scansThisEpisode }) >= Self.maxScansPerEpisode {
            if !environment.displayIsAwake() { stateLock.withLock { scansThisEpisode = 0 } }
            return .retriesExhausted
        }
        if case .refuse(let reason) = VerificationGate.lockScreen(settings, accessibilityTrusted: environment.accessibilityTrusted()) {
            // Paused / turned off are the user's choice, not problems worth reporting.
            return reason == VerificationGate.accessibilityMissing ? report(reason) : .blocked(reason)
        }
        guard environment.displayIsAwake() else { return .displayAsleep }
        guard isCurrentWiFiAllowed else { return .blocked(Self.wifiRestrictionBlockReason) }

        if !stateLock.withLock({ gracePeriodElapsedThisEpisode }) {
            let gracePeriod = settings.lockScreenGracePeriod.seconds
            let lockStartedAt = initialObservation.lockStartedAtNanoseconds ?? environment.nowNanoseconds()
            let graceDeadline = lockStartedAt &+ UInt64(gracePeriod * 1_000_000_000)
            if environment.nowNanoseconds() < graceDeadline,
               !waitForGracePeriod(until: graceDeadline, episodeGeneration: episodeGeneration) {
                let observation = observeLockState()
                if observation.isLocked == false {
                    synchronizeLocalEpisode(to: observation.generation)
                    return .notLocked
                }
                if observation.generation != episodeGeneration {
                    synchronizeLocalEpisode(to: observation.generation)
                    return .blocked("lock episode changed")
                }
                if !environment.displayIsAwake() { return .displayAsleep }
                if !isCurrentWiFiAllowed { return .blocked(Self.wifiRestrictionBlockReason) }
                return .blocked(settings.paused ? "paused" : "stopped")
            }
            stateLock.withLock { gracePeriodElapsedThisEpisode = true }
        }
        guard shouldKeepScanning else {
            let observation = observeLockState()
            synchronizeLocalEpisode(to: observation.generation)
            if observation.isLocked == false { return .notLocked }
            if observation.generation != episodeGeneration { return .blocked("lock episode changed") }
            if !environment.displayIsAwake() { return .displayAsleep }
            if !isCurrentWiFiAllowed { return .blocked(Self.wifiRestrictionBlockReason) }
            return .blocked(settings.paused ? "paused" : "stopped")
        }
        guard settings.lockScreenEpisodeGeneration == episodeGeneration else {
            synchronizeLocalEpisode(to: settings.lockScreenEpisodeGeneration)
            onEvent(.lockScreenScanEnded)
            return .blocked("lock episode changed")
        }

        let password: String
        do {
            password = try environment.loadPassword()
        } catch {
            return report("stored password unavailable (\(error))")
        }

        stateLock.withLock { scansThisEpisode += 1 }
        onEvent(.lockScreenScanning)
        let outcome = matcher.run(
            timeout: Self.scanWindow, requiredConsecutive: 2, waitForTurn: 0,
            keepGoing: { self.shouldKeepScanning && self.settings.lockScreenEpisodeGeneration == episodeGeneration }
        )
        if settings.lockScreenEpisodeGeneration != episodeGeneration {
            synchronizeLocalEpisode(to: settings.lockScreenEpisodeGeneration)
            onEvent(.lockScreenScanEnded)
            return .blocked("lock episode changed")
        }
        guard outcome.matched else {
            if let failure = outcome.failure {
                onEvent(.lockScreenScanEnded)
                return report(failure)
            }
            if !isCurrentWiFiAllowed {
                onEvent(.lockScreenScanEnded)
                return .blocked(Self.wifiRestrictionBlockReason)
            }
            if !shouldKeepScanning {
                onEvent(.lockScreenScanEnded)
            } else if outcome.mismatched {
                onEvent(.lockScreenNoMatch(details: outcome.debugSummary))
                waitOutAnimation(Self.noMatchCooldown)
            } else {
                onEvent(.lockScreenNoFace(details: outcome.debugSummary))
                waitOutAnimation(Self.noFaceCooldown)
            }
            return .noMatch
        }

        guard shouldKeepScanning else {
            onEvent(.lockScreenScanEnded)
            let observation = observeLockState()
            if observation.isLocked == false {
                synchronizeLocalEpisode(to: observation.generation)
                return .notLocked
            }
            return isCurrentWiFiAllowed ? .blocked(settings.paused ? "paused" : "stopped")
                : .blocked(Self.wifiRestrictionBlockReason)
        }
        let watcher = ScreensaverWatcher(
            lockChecker: ClosureLockChecker(check: { self.observeLockState().isLocked }),
            typist: typist, wakeDisplay: environment.wakeDisplay
        )
        do {
            let submission = try watcher.attemptUnlock(password: password) { [self] password in
                var typingCompleted = false
                let submission = try self.settings.withLockScreenPasswordAttempt(
                    episodeGeneration: episodeGeneration, isLocked: self.environment.isLocked,
                    nowNanoseconds: self.environment.nowNanoseconds,
                    isEligible: { self.canSubmitPassword && self.isCurrentWiFiAllowed }
                ) {
                    typingCompleted = try self.typist.typeAndReturn(password, shouldContinue: {
                        self.shouldContinuePasswordTyping(for: episodeGeneration)
                    })
                }
                if submission == .submitted && !typingCompleted { return .cancelled }
                return submission
            }
            switch submission {
            case .submitted: break
            case .alreadyAttempted:
                onEvent(.lockScreenScanEnded)
                return .alreadyAttempted
            case .lockEpisodeChanged:
                synchronizeLocalEpisode(to: settings.lockScreenEpisodeGeneration)
                onEvent(.lockScreenScanEnded)
                return .blocked("lock episode changed")
            case .lockStateUnknown:
                onEvent(.lockScreenScanEnded)
                return .blocked("lock state unknown")
            case .cancelled:
                onEvent(.lockScreenScanEnded)
                let observation = observeLockState()
                if observation.isLocked == false {
                    synchronizeLocalEpisode(to: observation.generation)
                    return .notLocked
                }
                if observation.isLocked == nil { return .blocked("lock state unknown") }
                if observation.generation != episodeGeneration {
                    synchronizeLocalEpisode(to: observation.generation)
                    return .blocked("lock episode changed")
                }
                if !environment.displayIsAwake() { return .displayAsleep }
                return isCurrentWiFiAllowed ? .blocked(settings.paused ? "paused" : "stopped")
                    : .blocked(Self.wifiRestrictionBlockReason)
            }
        } catch {
            onEvent(.lockScreenScanEnded)
            if sampleAndResetAfterConfirmedUnlock() { return .notLocked }
            if !environment.displayIsAwake() { return .displayAsleep }
            if !shouldKeepScanning {
                return isCurrentWiFiAllowed ? .blocked(settings.paused ? "paused" : "stopped")
                    : .blocked(Self.wifiRestrictionBlockReason)
            }
            return .typingFailed("\(error)")
        }

        // Poll rather than sleep-then-check-once: a correct password unlocks in well
        // under a second, and the HUD should appear the moment it does, not after a
        // flat wait. Still gives a wrong/stale password the full window before giving up.
        var elapsed: TimeInterval = 0
        while elapsed < Self.unlockConfirmationDelay {
            environment.sleep(Self.unlockPollInterval)
            elapsed += Self.unlockPollInterval
            let observation = settings.observeLockScreenState(isLocked: environment.isLocked, nowNanoseconds: environment.nowNanoseconds)
            if observation.isLocked == false {
                synchronizeLocalEpisode(to: observation.generation)
                onEvent(.lockScreenUnlocked(summary: outcome.summary))
                return .unlocked
            }
            if observation.generation != episodeGeneration {
                synchronizeLocalEpisode(to: observation.generation)
                onEvent(.lockScreenScanEnded)
                return .blocked("lock episode changed")
            }
        }
        onEvent(.lockScreenPasswordRejected(episodeGeneration: episodeGeneration))
        return .passwordRejected
    }

    private var shouldKeepScanning: Bool {
        let observation = observeLockState()
        return observation.isLocked == true && canSubmitPassword && isCurrentWiFiAllowed
    }

    private func observeLockState() -> LockScreenObservation {
        settings.observeLockScreenState(isLocked: environment.isLocked, nowNanoseconds: environment.nowNanoseconds)
    }

    private var canSubmitPassword: Bool {
        !isStopRequested && !settings.paused && environment.displayIsAwake()
    }

    private var isCurrentWiFiAllowed: Bool {
        guard settings.lockScreenWiFiRestrictionEnabled else { return true }
        return settings.isLockScreenWiFiAllowed(currentNetwork: environment.currentWiFiNetwork())
    }

    private func sampleAndResetAfterConfirmedUnlock() -> Bool {
        let observation = observeLockState()
        guard observation.isLocked == false else { return false }
        synchronizeLocalEpisode(to: observation.generation)
        return true
    }

    private func shouldContinuePasswordTyping(for episodeGeneration: UInt64) -> Bool {
        let observation = observeLockState()
        guard observation.isLocked == true, observation.generation == episodeGeneration else {
            synchronizeLocalEpisode(to: observation.generation)
            return false
        }
        return canSubmitPassword && isCurrentWiFiAllowed
    }

    private func synchronizeLocalEpisode(to generation: UInt64) {
        stateLock.withLock {
            guard observedEpisodeGeneration != generation else { return }
            observedEpisodeGeneration = generation
            scansThisEpisode = 0
            gracePeriodElapsedThisEpisode = false
            lastReportedProblem = nil
        }
    }

    private func waitOutAnimation(_ duration: TimeInterval) {
        var waited: TimeInterval = 0
        while waited < duration, shouldKeepScanning {
            environment.sleep(0.25)
            waited += 0.25
        }
    }

    private func waitForGracePeriod(until deadline: UInt64, episodeGeneration: UInt64) -> Bool {
        while shouldKeepScanning, settings.lockScreenEpisodeGeneration == episodeGeneration {
            let now = environment.nowNanoseconds()
            guard now < deadline else { return true }
            let remaining = TimeInterval(deadline - now) / 1_000_000_000
            environment.sleep(min(Self.pollInterval, remaining))
        }
        return environment.nowNanoseconds() >= deadline
            && shouldKeepScanning
            && settings.lockScreenEpisodeGeneration == episodeGeneration
    }

    private func report(_ problem: String) -> LockScreenTick {
        let isNew = stateLock.withLock { () -> Bool in
            defer { lastReportedProblem = problem }
            return lastReportedProblem != problem
        }
        if isNew { onEvent(.lockScreenProblem(problem)) }
        return .blocked(problem)
    }
}

struct ClosureLockChecker: LockStateChecking {
    let check: () -> Bool?
    func isLocked() -> Bool? { check() }
}
