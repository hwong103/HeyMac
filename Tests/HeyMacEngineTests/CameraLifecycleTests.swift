import Foundation
import Testing
@testable import HeyMacEngine

@Test func stalledFirstAttemptRetriesOnceAndNextStartBeginsFresh() throws {
    var attempts = 0
    var cleanups = 0

    try CameraStartupRecovery.run(
        deadline: nil,
        shouldContinue: { true },
        stopAndReset: { cleanups += 1 },
        attempt: { _ in
            attempts += 1
            if attempts == 1 { throw CameraCaptureError.firstFrameTimedOut }
        }
    )

    #expect(attempts == 2)
    #expect(cleanups == 1)

    try CameraStartupRecovery.run(
        deadline: nil,
        shouldContinue: { true },
        stopAndReset: { cleanups += 1 },
        attempt: { _ in attempts += 1 }
    )

    #expect(attempts == 3)
    #expect(cleanups == 1)
}

@Test func exhaustedRetryCleansUpBothAttemptsAndPropagatesTimeout() {
    var attempts = 0
    var cleanups = 0
    var failure: String?

    do {
        try CameraStartupRecovery.run(
            deadline: nil,
            shouldContinue: { true },
            stopAndReset: { cleanups += 1 },
            attempt: { _ in
                attempts += 1
                throw CameraCaptureError.firstFrameTimedOut
            }
        )
    } catch {
        failure = error.localizedDescription
    }

    #expect(failure == "The camera started but did not provide a frame.")
    #expect(attempts == 2)
    #expect(cleanups == 2)
}

@Test func startupDeadlinePreventsRetryAfterFirstAttemptTimesOut() {
    var now: TimeInterval = 0
    var attempts = 0
    var cleanups = 0
    var failure: String?

    do {
        try CameraStartupRecovery.run(
            deadline: 1,
            now: { now },
            shouldContinue: { true },
            stopAndReset: { cleanups += 1 },
            attempt: { _ in
                attempts += 1
                now = 1
                throw CameraCaptureError.firstFrameTimedOut
            }
        )
    } catch {
        failure = error.localizedDescription
    }

    #expect(failure == "Camera startup was cancelled.")
    #expect(attempts == 1)
    #expect(cleanups == 1)
}
