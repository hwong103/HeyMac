import Foundation
import Darwin
import HeyMacCore

public struct LockScreenObservation: Equatable, Sendable {
    public let isLocked: Bool?
    public let generation: UInt64
    public let attemptWasClaimed: Bool
    public let lockStartedAtNanoseconds: UInt64?

    public init(isLocked: Bool?, generation: UInt64, attemptWasClaimed: Bool, lockStartedAtNanoseconds: UInt64? = nil) {
        self.isLocked = isLocked
        self.generation = generation
        self.attemptWasClaimed = attemptWasClaimed
        self.lockStartedAtNanoseconds = lockStartedAtNanoseconds
    }
}

public enum MatchStrictness: String, CaseIterable, Sendable {
    case relaxed, normal, strict

    public var threshold: Float {
        switch self {
        case .relaxed: return 0.45
        case .normal: return 0.5
        case .strict: return 0.6
        }
    }

    public var title: String {
        switch self {
        case .relaxed: return "Relaxed"
        case .normal: return "Normal"
        case .strict: return "Strict"
        }
    }
}

public enum LockScreenGracePeriod: Int, CaseIterable, Sendable {
    case off = 0
    case fiveSeconds = 5
    case tenSeconds = 10
    case fifteenSeconds = 15

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var title: String {
        switch self {
        case .off: "Off"
        case .fiveSeconds: "5 seconds"
        case .tenSeconds: "10 seconds"
        case .fifteenSeconds: "15 seconds"
        }
    }
}

/// Non-secret preferences. Secrets (enrollment, login password) stay in SecureStore.
public final class EngineSettings: @unchecked Sendable {
    // The password attempt's per-keystroke guard re-reads the episode generation
    // while the same attempt lock is held, so this lock must permit that nested read.
    private static let lockScreenAttemptStateLock = NSRecursiveLock()

    private enum Key {
        static let onboardingComplete = "onboardingComplete"
        static let setupComplete = "setupComplete"
        static let lockScreenEnabled = "lockScreenEnabled"
        static let paused = "paused"
        static let lockScreenPasswordAttemptedThisEpisode = "lockScreenPasswordAttemptedThisEpisode"
        static let lockScreenEpisodeGeneration = "lockScreenEpisodeGeneration"
        static let lastObservedLockScreenState = "lastObservedLockScreenState"
        static let lockScreenEpisodeStartedAt = "lockScreenEpisodeStartedAt"
        static let lockScreenEpisodeClockSession = "lockScreenEpisodeClockSession"
        static let legacyLockScreenNeedsPassword = "lockScreenNeedsPassword"
        static let strictness = "matchStrictness"
        static let launchAtLogin = "launchAtLogin"
        static let preferredCameraUniqueID = "preferredCameraUniqueID"
        static let lockScreenGracePeriod = "lockScreenGracePeriod"
        static let lockScreenWiFiRestrictionEnabled = "lockScreenWiFiRestrictionEnabled"
        static let allowedLockScreenWiFiNetworks = "allowedLockScreenWiFiNetworks"
        static let all = [onboardingComplete, setupComplete, lockScreenEnabled, paused, lockScreenPasswordAttemptedThisEpisode, lockScreenEpisodeGeneration, lastObservedLockScreenState, lockScreenEpisodeStartedAt, lockScreenEpisodeClockSession, strictness, launchAtLogin, preferredCameraUniqueID, lockScreenGracePeriod, lockScreenWiFiRestrictionEnabled, allowedLockScreenWiFiNetworks]
    }

    private static let processSessionIdentifier = UUID().uuidString
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.removeObject(forKey: Key.legacyLockScreenNeedsPassword)
    }

    public var onboardingComplete: Bool {
        get { defaults.object(forKey: Key.onboardingComplete) as? Bool ?? setupComplete }
        set { defaults.set(newValue, forKey: Key.onboardingComplete) }
    }

    public var setupComplete: Bool {
        get { defaults.bool(forKey: Key.setupComplete) }
        set { defaults.set(newValue, forKey: Key.setupComplete) }
    }

    public var lockScreenEnabled: Bool {
        get { defaults.bool(forKey: Key.lockScreenEnabled) }
        set { defaults.set(newValue, forKey: Key.lockScreenEnabled) }
    }

    public var paused: Bool {
        get { defaults.bool(forKey: Key.paused) }
        set { defaults.set(newValue, forKey: Key.paused) }
    }

    /// Persists the once-per-lock safety latch across Hey Mac restarts. The unlocker clears
    /// it only after macOS confirms that this lock episode ended.
    public var lockScreenPasswordAttemptedThisEpisode: Bool {
        Self.lockScreenAttemptStateLock.withLock { defaults.bool(forKey: Key.lockScreenPasswordAttemptedThisEpisode) }
    }

    public var lockScreenEpisodeGeneration: UInt64 {
        Self.lockScreenAttemptStateLock.withLock { UInt64(max(0, defaults.integer(forKey: Key.lockScreenEpisodeGeneration))) }
    }

    /// Records confirmed lock transitions shared by overlapping engine instances.
    /// Unknown lock state must never be recorded as either transition.
    @discardableResult
    public func observeLockScreenState(
        isLocked: () -> Bool?, nowNanoseconds: () -> UInt64 = { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) }
    ) -> LockScreenObservation {
        Self.lockScreenAttemptStateLock.withLock {
            let lockState = isLocked()
            if let lockState { _ = recordLockScreenState(isLocked: lockState, nowNanoseconds: nowNanoseconds()) }
            let lockedAt = (defaults.object(forKey: Key.lockScreenEpisodeStartedAt) as? NSNumber)?.uint64Value
            return LockScreenObservation(
                isLocked: lockState,
                generation: UInt64(max(0, defaults.integer(forKey: Key.lockScreenEpisodeGeneration))),
                attemptWasClaimed: defaults.bool(forKey: Key.lockScreenPasswordAttemptedThisEpisode),
                lockStartedAtNanoseconds: lockedAt
            )
        }
    }

    private func recordLockScreenState(isLocked: Bool, nowNanoseconds: UInt64) -> UInt64 {
        let previous = defaults.object(forKey: Key.lastObservedLockScreenState) as? Bool
        if previous != isLocked {
            let nextGeneration = max(0, defaults.integer(forKey: Key.lockScreenEpisodeGeneration)) &+ 1
            defaults.set(nextGeneration, forKey: Key.lockScreenEpisodeGeneration)
            defaults.set(isLocked, forKey: Key.lastObservedLockScreenState)
            if isLocked {
                defaults.set(nowNanoseconds, forKey: Key.lockScreenEpisodeStartedAt)
                defaults.set(Self.processSessionIdentifier, forKey: Key.lockScreenEpisodeClockSession)
            }
        } else if isLocked && (
            defaults.string(forKey: Key.lockScreenEpisodeClockSession) != Self.processSessionIdentifier
                || defaults.object(forKey: Key.lockScreenEpisodeStartedAt) == nil
        ) {
            // Migrate an already-locked install that predates persisted episode times.
            // A monotonic instant belongs to this process session; restart conservatively.
            defaults.set(nowNanoseconds, forKey: Key.lockScreenEpisodeStartedAt)
            defaults.set(Self.processSessionIdentifier, forKey: Key.lockScreenEpisodeClockSession)
        }
        if !isLocked {
            defaults.removeObject(forKey: Key.lockScreenEpisodeStartedAt)
            defaults.removeObject(forKey: Key.lockScreenEpisodeClockSession)
        }
        if !isLocked, defaults.bool(forKey: Key.lockScreenPasswordAttemptedThisEpisode) {
            defaults.set(false, forKey: Key.lockScreenPasswordAttemptedThisEpisode)
        }
        return UInt64(max(0, defaults.integer(forKey: Key.lockScreenEpisodeGeneration)))
    }

    /// Serializes the final lock check, latch claim, and password injection against
    /// confirmed-unlock resets from another engine instance.
    public func withLockScreenPasswordAttempt(
        episodeGeneration: UInt64, isLocked: () -> Bool?,
        nowNanoseconds: () -> UInt64 = { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) },
        isEligible: () -> Bool, submit: () throws -> Void
    ) throws -> PasswordSubmissionResult {
        try Self.lockScreenAttemptStateLock.withLock {
            let lockState = isLocked()
            guard let lockState else { return .lockStateUnknown }
            let generation = recordLockScreenState(isLocked: lockState, nowNanoseconds: nowNanoseconds())
            guard lockState else { return .lockEpisodeChanged }
            guard generation == episodeGeneration else { return .lockEpisodeChanged }
            guard isEligible() else { return .cancelled }
            guard !defaults.bool(forKey: Key.lockScreenPasswordAttemptedThisEpisode) else { return .alreadyAttempted }
            defaults.set(true, forKey: Key.lockScreenPasswordAttemptedThisEpisode)
            try submit()
            return .submitted
        }
    }

    /// Time to wait after a lock is detected before starting a face scan. Older installs
    /// get the 10 second default; users can choose a shorter delay or turn it off.
    public var lockScreenGracePeriod: LockScreenGracePeriod {
        get { LockScreenGracePeriod(rawValue: defaults.object(forKey: Key.lockScreenGracePeriod) as? Int ?? 10) ?? .tenSeconds }
        set { defaults.set(newValue.rawValue, forKey: Key.lockScreenGracePeriod) }
    }

    /// When enabled, face unlock is permitted only on an explicitly allowed Wi-Fi SSID.
    /// SSIDs are a convenience boundary and can be imitated; this is not authentication.
    public var lockScreenWiFiRestrictionEnabled: Bool {
        get { defaults.bool(forKey: Key.lockScreenWiFiRestrictionEnabled) }
        set { defaults.set(newValue, forKey: Key.lockScreenWiFiRestrictionEnabled) }
    }

    public var allowedLockScreenWiFiNetworks: [WiFiNetworkIdentity] {
        get {
            (defaults.array(forKey: Key.allowedLockScreenWiFiNetworks) as? [[String: Any]] ?? []).compactMap { entry in
                guard let data = entry["ssidData"] as? Data,
                      let name = entry["name"] as? String,
                      !data.isEmpty else { return nil }
                return WiFiNetworkIdentity(ssidData: data, name: name)
            }
        }
        set {
            var seen = Set<Data>()
            let unique = newValue.filter { !$0.ssidData.isEmpty && seen.insert($0.ssidData).inserted }
                .sorted { $0.ssidData.lexicographicallyPrecedes($1.ssidData) }
            defaults.set(unique.map { ["ssidData": $0.ssidData, "name": $0.name] }, forKey: Key.allowedLockScreenWiFiNetworks)
        }
    }

    public func isLockScreenWiFiAllowed(currentNetwork: WiFiNetworkIdentity?) -> Bool {
        guard lockScreenWiFiRestrictionEnabled else { return true }
        guard let currentNetwork, !currentNetwork.ssidData.isEmpty else { return false }
        return allowedLockScreenWiFiNetworks.contains { $0.ssidData == currentNetwork.ssidData }
    }

    /// Adds only the exact network identity shown to the user if it is still current.
    @discardableResult
    public func addAllowedLockScreenWiFiNetwork(
        displayedNetwork: WiFiNetworkIdentity?, currentNetwork: WiFiNetworkIdentity?
    ) -> Bool {
        guard lockScreenWiFiRestrictionEnabled,
              let displayedNetwork,
              let currentNetwork,
              !currentNetwork.ssidData.isEmpty,
              displayedNetwork.ssidData == currentNetwork.ssidData else { return false }
        allowedLockScreenWiFiNetworks.append(currentNetwork)
        return true
    }

    public var strictness: MatchStrictness {
        get { MatchStrictness(rawValue: defaults.string(forKey: Key.strictness) ?? "") ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: Key.strictness) }
    }

    public var launchAtLogin: Bool {
        get { defaults.object(forKey: Key.launchAtLogin) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.launchAtLogin) }
    }

    /// Empty means automatic selection (external cameras are preferred when the built-in camera is unavailable).
    public var preferredCameraUniqueID: String? {
        get { defaults.string(forKey: Key.preferredCameraUniqueID) }
        set { if let newValue { defaults.set(newValue, forKey: Key.preferredCameraUniqueID) } else { defaults.removeObject(forKey: Key.preferredCameraUniqueID) } }
    }

    public func resetAll() {
        Self.lockScreenAttemptStateLock.withLock {
            Key.all.forEach { defaults.removeObject(forKey: $0) }
        }
    }
}
