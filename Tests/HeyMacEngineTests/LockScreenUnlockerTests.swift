import Testing
import Foundation
import HeyMacCore
@testable import HeyMacEngine

private func makeUnlocker(
    system: FakeSystem, matcher: FakeMatcher, typist: PasswordTyping, settings: EngineSettings, recorder: EventRecorder
) -> LockScreenUnlocker {
    LockScreenUnlocker(
        matcher: matcher, typist: typist, settings: settings,
        environment: system.environment(), onEvent: { recorder.record($0) }
    )
}

@Test func typesThePasswordWhenTheFaceMatches() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenWiFiRestrictionEnabled = true
        $0.allowedLockScreenWiFiNetworks = [WiFiNetworkIdentity(ssidData: Data("Home".utf8), name: "Home")]
    }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .unlocked)
    #expect(typist.typed == ["hunter2"])
    #expect(recorder.events == [.lockScreenScanning, .lockScreenUnlocked(summary: matchedOutcome().summary)])
}

@Test func disallowedOrUnknownWiFiPreventsCameraScan() {
    let home = WiFiNetworkIdentity(ssidData: Data("Home".utf8), name: "Home")
    for network in [Optional(WiFiNetworkIdentity(ssidData: Data("Office".utf8), name: "Office")), nil] {
        let system = FakeSystem()
        system.wifiNetwork = network
        let matcher = FakeMatcher()
        matcher.outcome = matchedOutcome()
        let settings = makeTestSettings {
            $0.lockScreenEnabled = true
            $0.lockScreenGracePeriod = .off
            $0.lockScreenWiFiRestrictionEnabled = true
            $0.allowedLockScreenWiFiNetworks = [home]
        }
        let typist = FakeTypist(system: system, unlocks: true)
        let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

        #expect(unlocker.tick() == .blocked("Wi-Fi network is not allowed or unavailable"))
        #expect(matcher.callCount == 0)
        #expect(typist.typed.isEmpty)
    }
}

@Test func networkChangeDuringScanCancelsBeforePasswordTyping() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    var continuationAllowed: Bool?
    matcher.beforeKeepGoing = { system.wifiNetwork = WiFiNetworkIdentity(ssidData: Data("Office".utf8), name: "Office") }
    matcher.onKeepGoing = { continuationAllowed = $0 }
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
        $0.lockScreenWiFiRestrictionEnabled = true
        $0.allowedLockScreenWiFiNetworks = [WiFiNetworkIdentity(ssidData: Data("Home".utf8), name: "Home")]
    }
    let typist = FakeTypist(system: system, unlocks: true)
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .blocked("Wi-Fi network is not allowed or unavailable"))
    #expect(typist.typed.isEmpty)
    #expect(continuationAllowed == false)

    system.wifiNetwork = WiFiNetworkIdentity(ssidData: Data("Home".utf8), name: "Home")
    matcher.beforeKeepGoing = nil
    #expect(unlocker.tick() == .unlocked)
    #expect(typist.typed == ["hunter2"])
}

@Test func networkChangeDuringTypingStopsFurtherPasswordCharacters() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
        $0.lockScreenWiFiRestrictionEnabled = true
        $0.allowedLockScreenWiFiNetworks = [WiFiNetworkIdentity(ssidData: Data("Home".utf8), name: "Home")]
    }
    let typist = WiFiChangeDuringTypingTypist(system: system)
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .blocked("Wi-Fi network is not allowed or unavailable"))
    #expect(typist.emitted == ["h"])
    #expect(settings.lockScreenPasswordAttemptedThisEpisode)
}

private final class WiFiChangeDuringTypingTypist: PasswordTyping {
    private let system: FakeSystem
    private(set) var emitted: [String] = []

    init(system: FakeSystem) { self.system = system }

    func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool {
        for character in text {
            guard shouldContinue() else { return false }
            emitted.append(String(character))
            system.wifiNetwork = WiFiNetworkIdentity(ssidData: Data("Office".utf8), name: "Office")
        }
        guard shouldContinue() else { return false }
        emitted.append("<return>")
        return true
    }
}

@Test func touchIDUnlockDuringTypingCancelsThePasswordRemainderAndReturn() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
    }
    let typist = TouchIDDuringTypingTypist(system: system)
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .notLocked)
    #expect(typist.emitted == ["h"])
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)
}

private final class TouchIDDuringTypingTypist: PasswordTyping {
    private let system: FakeSystem
    private let relockAfterUnlockObservation: Bool
    private(set) var emitted: [String] = []

    init(system: FakeSystem, relockAfterUnlockObservation: Bool = false) {
        self.system = system
        self.relockAfterUnlockObservation = relockAfterUnlockObservation
    }

    func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool {
        for character in text {
            guard shouldContinue() else {
                if relockAfterUnlockObservation { system.locked = true }
                return false
            }
            emitted.append(String(character))
            system.locked = false // Touch ID unlocks while the password is being sent.
        }
        guard shouldContinue() else { return false }
        emitted.append("<return>")
        return true
    }
}

@Test func touchIDUnlockObservedDuringTypingSurvivesImmediateRelock() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    var scanTimes: [TimeInterval] = []
    matcher.onRun = { scanTimes.append(system.slept.reduce(0, +)) }
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .fiveSeconds
    }
    let typist = TouchIDDuringTypingTypist(system: system, relockAfterUnlockObservation: true)
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .blocked("lock episode changed"))
    #expect(typist.emitted == ["h"])
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)

    matcher.outcome = VerificationOutcome()
    #expect(unlocker.tick() == .noMatch)
    #expect(scanTimes.count == 2)
    #expect(scanTimes[1] - scanTimes[0] >= 5)
}

@Test func anUnconfirmedPasswordOnlyBlocksItsCurrentLockAndFutureLocksCanRetry() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: false)
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .passwordRejected)
    #expect(recorder.events == [
        .lockScreenScanning,
        .lockScreenPasswordRejected(episodeGeneration: settings.lockScreenEpisodeGeneration)
    ])
    #expect(settings.lockScreenPasswordAttemptedThisEpisode)

    // Same lock episode: no second attempt.
    #expect(unlocker.tick() == .alreadyAttempted)

    // An unknown state must not clear the one-attempt latch for this episode.
    system.locked = nil
    #expect(unlocker.tick() == .blocked("lock state unknown"))
    system.locked = true
    #expect(unlocker.tick() == .alreadyAttempted)
    #expect(typist.typed.count == 1)

    // Restarting the engine during the same lock episode cannot send the password again.
    let restartedTypist = FakeTypist(system: system, unlocks: false)
    let restarted = makeUnlocker(system: system, matcher: matcher, typist: restartedTypist, settings: settings, recorder: EventRecorder())
    #expect(restarted.tick() == .alreadyAttempted)
    #expect(restartedTypist.typed.isEmpty)

    // Only a confirmed unlock ends the episode. The next lock gets one fresh attempt.
    system.locked = false
    #expect(unlocker.tick() == .notLocked)
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)
    system.locked = true
    #expect(unlocker.tick() == .passwordRejected)
    #expect(typist.typed.count == 2)
}

@Test func passwordAttemptIsAtomicallyClaimedAcrossOverlappingUnlockers() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
    }
    let firstTypist = FakeTypist(system: system, unlocks: false)
    let secondTypist = FakeTypist(system: system, unlocks: false)
    let first = makeUnlocker(system: system, matcher: matcher, typist: firstTypist, settings: settings, recorder: EventRecorder())
    let second = makeUnlocker(system: system, matcher: matcher, typist: secondTypist, settings: settings, recorder: EventRecorder())

    #expect(first.tick() == .passwordRejected)
    #expect(second.tick() == .alreadyAttempted)
    #expect(firstTypist.typed.count == 1)
    #expect(secondTypist.typed.isEmpty)
}

@Test func oldFaceMatchCannotUnlockANewEpisodeOrSkipItsGracePeriod() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .fiveSeconds
    }
    let typist = FakeTypist(system: system, unlocks: false)
    let first = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())
    let replacement = makeUnlocker(
        system: system, matcher: FakeMatcher(), typist: FakeTypist(system: system, unlocks: false),
        settings: settings, recorder: EventRecorder()
    )
    var scanTimes: [TimeInterval] = []
    matcher.onRun = { scanTimes.append(system.slept.reduce(0, +)) }

    system.onWakeDisplay = {
        // Model macOS briefly confirming an unlock while the display wakes, then
        // relocking before the original scan reaches its final pre-typing check.
        system.locked = false
        #expect(replacement.tick() == .notLocked)
        system.locked = true
    }

    #expect(first.tick() == .blocked("lock episode changed"))
    #expect(typist.typed.isEmpty)
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)

    // The next lock is a fresh episode: it must wait its full grace period and
    // obtain a new face match before it can submit anything.
    system.onWakeDisplay = nil
    #expect(first.tick() == .passwordRejected)
    #expect(scanTimes.count == 2)
    #expect(scanTimes[1] - scanTimes[0] >= 5)
    #expect(typist.typed == ["hunter2"])
}

@Test func faceScanIsDiscardedWhenAnotherEngineObservesUnlockAndRelock() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .fiveSeconds
    }
    let typist = FakeTypist(system: system, unlocks: false)
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: recorder)
    let replacement = makeUnlocker(
        system: system, matcher: FakeMatcher(), typist: FakeTypist(system: system, unlocks: false),
        settings: settings, recorder: EventRecorder()
    )
    var scanTimes: [TimeInterval] = []
    var simulatedUnlock = false
    matcher.onRun = {
        scanTimes.append(system.slept.reduce(0, +))
        guard !simulatedUnlock else { return }
        simulatedUnlock = true
        system.locked = false
        #expect(replacement.tick() == .notLocked)
        system.locked = true
    }

    #expect(unlocker.tick() == .blocked("lock episode changed"))
    #expect(typist.typed.isEmpty)
    #expect(unlocker.tick() == .passwordRejected)
    #expect(scanTimes.count == 2)
    #expect(scanTimes[1] - scanTimes[0] >= 5)
    #expect(typist.typed == ["hunter2"])
}

@Test func activeScanRecordsUnlockBeforeImmediateRelockAndResetsGraceAndScanBudget() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = VerificationOutcome()
    matcher.onKeepGoing = { canContinue in
        if !canContinue { system.locked = true }
    }
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .fiveSeconds
    }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: recorder)
    var scanTimes: [TimeInterval] = []

    // Capture fake elapsed time at the point the face matcher actually starts.
    matcher.onRun = {
        scanTimes.append(system.slept.reduce(0, +))
        if scanTimes.count == 2 {
            system.locked = false
            matcher.outcome = VerificationOutcome()
        } else if scanTimes.count == 3 {
            matcher.outcome = matchedOutcome()
        }
    }

    #expect(unlocker.tick() == .noMatch)
    #expect(unlocker.tick() == .blocked("lock episode changed"))
    #expect(typist.typed.isEmpty)
    #expect(recorder.events.contains(.lockScreenScanEnded))

    #expect(unlocker.tick() == .unlocked)
    #expect(scanTimes.count == 3)
    #expect(scanTimes[2] - scanTimes[1] >= 5)
    #expect(typist.typed == ["hunter2"])
}

@Test func confirmedUnlockClearsAttemptBeforeTheNextLockWithoutAnIdlePoll() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
    }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .unlocked)
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)
    system.locked = true
    #expect(unlocker.tick() == .unlocked)
    #expect(typist.typed.count == 2)
}

@Test func replacementObservingUnlockClearsLatchBeforeAnImmediateRelock() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.lockScreenGracePeriod = .off
    }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: recorder)
    var replacement: LockScreenUnlocker?

    system.onSleep = { _ in
        guard system.locked == false, replacement == nil else { return }
        replacement = makeUnlocker(
            system: system, matcher: FakeMatcher(), typist: FakeTypist(system: system, unlocks: false),
            settings: settings, recorder: EventRecorder()
        )
        #expect(replacement?.tick() == .notLocked)
        system.locked = true
    }

    // The replacement observes the brief confirmed unlock before the prior engine polls,
    // clears that lock episode's claim, and the immediate relock gets one new attempt.
    #expect(unlocker.tick() == .blocked("lock episode changed"))
    #expect(!settings.lockScreenPasswordAttemptedThisEpisode)
    #expect(recorder.events.allSatisfy { event in
        if case .lockScreenPasswordRejected = event { return false }
        return true
    })
    #expect(unlocker.tick() == .unlocked)
    #expect(typist.typed.count == 2)
}

@Test func pausedNeverTouchesTheCamera() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings {
        $0.lockScreenEnabled = true
        $0.paused = true
    }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .blocked("paused"))
    #expect(matcher.callCount == 0)
    #expect(typist.typed.isEmpty)
}

@Test func missingAccessibilityIsReportedOnce() {
    let system = FakeSystem()
    system.accessibilityTrusted = false
    let matcher = FakeMatcher()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .blocked(VerificationGate.accessibilityMissing))
    #expect(unlocker.tick() == .blocked(VerificationGate.accessibilityMissing))
    #expect(recorder.events == [.lockScreenProblem(VerificationGate.accessibilityMissing)])
    #expect(matcher.callCount == 0)
}

@Test func aSleepingDisplayKeepsTheCameraOff() {
    let system = FakeSystem()
    system.displayAwake = false
    let matcher = FakeMatcher()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .displayAsleep)
    #expect(matcher.callCount == 0)
}

@Test func anUnknownLockStateNeverTypes() {
    let system = FakeSystem()
    system.locked = nil
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let typist = FakeTypist(system: system, unlocks: true)
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: typist, settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .blocked("lock state unknown"))
    #expect(typist.typed.isEmpty)
}

private struct ThrowingTypist: PasswordTyping {
    struct Failure: Error {}
    func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool { throw Failure() }
}

@Test func lockGracePeriodDelaysOnlyTheFirstScanInEachLockEpisode() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    var sleepAtScan: [TimeInterval] = []
    matcher.onRun = { sleepAtScan.append(system.slept.reduce(0, +)) }
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .noMatch)
    #expect(unlocker.tick() == .noMatch)
    #expect(sleepAtScan.count == 2)
    #expect(sleepAtScan[0] >= LockScreenGracePeriod.tenSeconds.seconds)
    #expect(sleepAtScan[1] - sleepAtScan[0] < LockScreenGracePeriod.tenSeconds.seconds)

    system.locked = false
    #expect(unlocker.tick() == .notLocked)
    system.locked = true
    #expect(unlocker.tick() == .noMatch)
    #expect(sleepAtScan[2] - sleepAtScan[1] >= LockScreenGracePeriod.tenSeconds.seconds)
}

@Test func gracePeriodElapsedWhileDisplaySleepsDoesNotRestartOnWake() {
    let system = FakeSystem()
    system.displayAwake = false
    let matcher = FakeMatcher()
    var sleptAtMatcher: TimeInterval?
    matcher.onRun = { sleptAtMatcher = system.slept.reduce(0, +) }
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: false), settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .displayAsleep)
    system.nowNanoseconds += UInt64((LockScreenGracePeriod.tenSeconds.seconds + 2) * 1_000_000_000)
    system.displayAwake = true

    #expect(unlocker.tick() == .noMatch)
    #expect(sleptAtMatcher == 0)
}

@Test func gracePeriodKeepsRemainingDelayAfterEarlyWake() {
    let system = FakeSystem()
    system.displayAwake = false
    let lockStartedAt = system.nowNanoseconds
    let matcher = FakeMatcher()
    var timeAtMatcher: UInt64?
    var sleptAtMatcher: TimeInterval?
    matcher.onRun = {
        timeAtMatcher = system.nowNanoseconds
        sleptAtMatcher = system.slept.reduce(0, +)
    }
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: false), settings: settings, recorder: EventRecorder())

    #expect(unlocker.tick() == .displayAsleep)
    system.nowNanoseconds += 4_000_000_000
    system.displayAwake = true

    #expect(unlocker.tick() == .noMatch)
    #expect(sleptAtMatcher == 6)
    #expect(timeAtMatcher.map { $0 - lockStartedAt } == 10_000_000_000)
}

@Test func gracePeriodCountsSuspensionDuringActiveGraceWait() {
    let system = FakeSystem()
    let lockStartedAt = system.nowNanoseconds
    let matcher = FakeMatcher()
    var timeAtMatcher: UInt64?
    var sleptAtMatcher: TimeInterval?
    matcher.onRun = {
        timeAtMatcher = system.nowNanoseconds
        sleptAtMatcher = system.slept.reduce(0, +)
    }
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: false), settings: settings, recorder: EventRecorder())
    var simulatedSuspension = false
    system.onSleep = { _ in
        guard !simulatedSuspension else { return }
        simulatedSuspension = true
        system.nowNanoseconds += 12_000_000_000
    }

    #expect(unlocker.tick() == .noMatch)
    #expect(simulatedSuspension)
    #expect(sleptAtMatcher == LockScreenUnlocker.pollInterval)
    #expect(timeAtMatcher.map { $0 - lockStartedAt } == 12_250_000_000)
}

@Test func unlockingDuringGracePeriodDoesNotStartCameraScan() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: EventRecorder())
    system.onSleep = { _ in
        if system.slept.reduce(0, +) >= 1 { system.locked = false }
    }

    #expect(unlocker.tick() == .notLocked)
    #expect(matcher.callCount == 0)
}

@Test func aScanWithNoFaceClosesQuietly() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .noMatch)
    #expect(recorder.events == [.lockScreenScanning, .lockScreenNoFace(details: matcher.outcome.debugSummary)])
    #expect(system.slept.reduce(0, +) >= LockScreenUnlocker.noFaceCooldown)
}

@Test func aWrongFaceShowsTheFailure() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome.mismatched = true
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .noMatch)
    #expect(recorder.events == [.lockScreenScanning, .lockScreenNoMatch(details: matcher.outcome.debugSummary)])
    #expect(system.slept.reduce(0, +) >= LockScreenUnlocker.noMatchCooldown)
}

@Test func scanningStopsAfterOneRetryPerLock() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .noMatch)
    #expect(unlocker.tick() == .noMatch)
    #expect(unlocker.tick() == .retriesExhausted)
    #expect(matcher.callCount == 2)

    system.locked = false
    #expect(unlocker.tick() == .notLocked)
    system.locked = true
    #expect(unlocker.tick() == .noMatch)
    #expect(matcher.callCount == 3)
}

@Test func aScanCutShortByAnUnlockJustClosesTheIndicator() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.onRun = { system.locked = false }  // unlocked another way while scanning
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .noMatch)
    #expect(recorder.events == [.lockScreenScanning, .lockScreenScanEnded])
}

@Test func aSuccessfulUnlockDoesNotEmitScanEnded() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: FakeTypist(system: system, unlocks: true), settings: settings, recorder: recorder)

    #expect(unlocker.tick() == .unlocked)
    #expect(!recorder.events.contains(.lockScreenScanEnded))
}

@Test func aTypingFailureClosesTheIndicator() {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    matcher.outcome = matchedOutcome()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker = makeUnlocker(system: system, matcher: matcher, typist: ThrowingTypist(), settings: settings, recorder: recorder)

    guard case .typingFailed = unlocker.tick() else { Issue.record("expected .typingFailed"); return }
    #expect(recorder.events == [.lockScreenScanning, .lockScreenScanEnded])
}
