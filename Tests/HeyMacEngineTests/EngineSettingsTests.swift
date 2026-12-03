import Testing
import Foundation
@testable import HeyMacEngine

@Test func settingsRoundTripAndResetToDefaults() throws {
    let settings = makeTestSettings()
    #expect(settings.strictness == .normal)
    #expect(settings.launchAtLogin == true)
    #expect(settings.lockScreenGracePeriod == .tenSeconds)
    #expect(!settings.lockScreenWiFiRestrictionEnabled)
    #expect(settings.allowedLockScreenWiFiSSIDs.isEmpty)

    settings.lockScreenEnabled = true
    let generation = settings.observeLockScreenState(isLocked: { true }).generation
    #expect(try settings.withLockScreenPasswordAttempt(
        episodeGeneration: generation, isLocked: { true }, isEligible: { true }, submit: {}
    ) == .submitted)
    settings.strictness = .strict
    settings.launchAtLogin = false
    settings.lockScreenGracePeriod = .off
    settings.lockScreenWiFiRestrictionEnabled = true
    settings.allowedLockScreenWiFiSSIDs = ["Home", "Guest", "Home"]
    #expect(settings.strictness.threshold == 0.6)

    settings.resetAll()
    #expect(settings.setupComplete == false)
    #expect(settings.lockScreenEnabled == false)
    #expect(settings.lockScreenPasswordAttemptedThisEpisode == false)
    #expect(settings.strictness == .normal)
    #expect(settings.launchAtLogin == true)
    #expect(settings.lockScreenGracePeriod == .tenSeconds)
    #expect(!settings.lockScreenWiFiRestrictionEnabled)
    #expect(settings.allowedLockScreenWiFiSSIDs.isEmpty)
}

@Test func lockScreenWiFiPolicyFailsClosedAndUsesExactAllowedNames() {
    let settings = makeTestSettings()
    #expect(settings.isLockScreenWiFiAllowed(currentSSID: nil)) // Restriction is opt-in.

    settings.lockScreenWiFiRestrictionEnabled = true
    #expect(!settings.isLockScreenWiFiAllowed(currentSSID: "Home")) // Empty allow-list.
    settings.allowedLockScreenWiFiSSIDs = ["Home"]
    #expect(settings.isLockScreenWiFiAllowed(currentSSID: "Home"))
    #expect(!settings.isLockScreenWiFiAllowed(currentSSID: "Office"))
    #expect(!settings.isLockScreenWiFiAllowed(currentSSID: nil))
    #expect(!settings.isLockScreenWiFiAllowed(currentSSID: "home"))
    settings.allowedLockScreenWiFiSSIDs = ["Café"]
    #expect(!settings.isLockScreenWiFiAllowed(currentSSID: "Cafe\u{301}"))
}

@Test func strictnessThresholdsAreOrdered() {
    #expect(MatchStrictness.relaxed.threshold < MatchStrictness.normal.threshold)
    #expect(MatchStrictness.normal.threshold < MatchStrictness.strict.threshold)
}

@Test func cameraSelectionUsesPreferenceThenExternalFallback() {
    let internalCamera = CameraChoice(uniqueID: "internal", isExternal: false)
    let externalCamera = CameraChoice(uniqueID: "usb", isExternal: true)
    #expect(CameraSelection.choose([internalCamera, externalCamera], preferredID: nil, clamshell: true) == externalCamera)
    #expect(CameraSelection.choose([internalCamera], preferredID: "usb", clamshell: true) == internalCamera)
    #expect(CameraSelection.choose([internalCamera, externalCamera], preferredID: "usb", clamshell: false) == externalCamera)
}

@Test func lockScreenNeedsPermissionAndAGoodPassword() {
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    #expect(VerificationGate.lockScreen(settings, accessibilityTrusted: true) == .allow)
    #expect(VerificationGate.lockScreen(settings, accessibilityTrusted: false) == .refuse(VerificationGate.accessibilityMissing))
}

@Test func legacyPasswordRejectionFlagIsRemovedWithoutDisablingTheGate() {
    let suiteName = "legacy-password-rejection-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set(true, forKey: "lockScreenNeedsPassword")
    let settings = EngineSettings(defaults: defaults)
    settings.setupComplete = true
    settings.lockScreenEnabled = true

    #expect(defaults.object(forKey: "lockScreenNeedsPassword") == nil)
    #expect(VerificationGate.lockScreen(settings, accessibilityTrusted: true) == .allow)
}

@Test func passwordAttemptSubmissionIsSharedAcrossSettingsInstancesAndLockTransitions() throws {
    let suiteName = "password-attempt-claim-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let first = EngineSettings(defaults: defaults)
    let second = EngineSettings(defaults: defaults)

    let generation = first.observeLockScreenState(isLocked: { true }).generation
    #expect(try first.withLockScreenPasswordAttempt(
        episodeGeneration: generation, isLocked: { true }, isEligible: { true }, submit: {}
    ) == .submitted)
    #expect(try second.withLockScreenPasswordAttempt(
        episodeGeneration: generation, isLocked: { true }, isEligible: { true }, submit: {}
    ) == .alreadyAttempted)
    let unknown = second.observeLockScreenState(isLocked: { nil })
    #expect(unknown.isLocked == nil)
    #expect(unknown.attemptWasClaimed)
    #expect(first.lockScreenEpisodeGeneration == generation)
    let unlocked = second.observeLockScreenState(isLocked: { false })
    #expect(unlocked.generation == generation + 1)
    #expect(!unlocked.attemptWasClaimed)
    #expect(first.lockScreenEpisodeGeneration == generation + 1)
    let nextGeneration = first.observeLockScreenState(isLocked: { true }).generation
    #expect(nextGeneration == generation + 2)
    #expect(try first.withLockScreenPasswordAttempt(
        episodeGeneration: nextGeneration, isLocked: { true }, isEligible: { true }, submit: {}
    ) == .submitted)
}

@Test func lockEpisodeStartPersistsAcrossObserversAndResetsAfterUnlock() {
    let suiteName = "lock-episode-start-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let first = EngineSettings(defaults: defaults)
    let second = EngineSettings(defaults: defaults)
    let startedAt: UInt64 = 1_000_000_000_000

    let initial = first.observeLockScreenState(isLocked: { true }, nowNanoseconds: { startedAt })
    let stillLocked = second.observeLockScreenState(isLocked: { true }, nowNanoseconds: { startedAt + 20_000_000_000 })
    #expect(initial.lockStartedAtNanoseconds == startedAt)
    #expect(stillLocked.lockStartedAtNanoseconds == startedAt)

    let unlocked = second.observeLockScreenState(isLocked: { false }, nowNanoseconds: { startedAt + 21_000_000_000 })
    #expect(unlocked.lockStartedAtNanoseconds == nil)

    let nextLockTime = startedAt + 30_000_000_000
    let nextLock = first.observeLockScreenState(isLocked: { true }, nowNanoseconds: { nextLockTime })
    #expect(nextLock.lockStartedAtNanoseconds == nextLockTime)
}

@Test func setupCanFinishWithoutEnrollingAFace() {
    let settings = EngineSettings(defaults: UserDefaults(suiteName: "setup-plan-\(UUID().uuidString)")!)
    #expect(!settings.onboardingComplete)
    settings.onboardingComplete = true
    #expect(settings.onboardingComplete)
    #expect(!settings.setupComplete)
    settings.resetAll()
    #expect(!settings.onboardingComplete)
}

@Test func existingEnrolledUsersHaveCompletedOnboarding() {
    let settings = makeTestSettings()
    #expect(settings.onboardingComplete)
    settings.onboardingComplete = true
    settings.setupComplete = false
    #expect(settings.onboardingComplete)
}
