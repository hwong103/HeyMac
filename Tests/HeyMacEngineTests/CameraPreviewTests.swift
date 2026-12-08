import CoreGraphics
import Foundation
import Testing
@testable import HeyMacEngine

private final class BlockingPreviewCamera: FrameSource, @unchecked Sendable {
    private let lock = NSLock()
    private let started = DispatchSemaphore(value: 0)
    private var stopCount = 0

    var stops: Int { lock.withLock { stopCount } }

    func start(shouldContinue: () -> Bool) throws {
        started.signal()
        while shouldContinue() { Thread.sleep(forTimeInterval: 0.005) }
        throw CameraCaptureError.captureCancelled
    }

    func waitUntilStarted() { started.wait() }
    func stop() { lock.withLock { stopCount += 1 } }
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? { nil }

    func start() throws { throw CameraCaptureError.noCameraDevice }
}

@Test func cancelledPreviewStartReleasesOwnedCamera() async throws {
    let camera = BlockingPreviewCamera()
    let preview = CameraPreview(camera: camera)
    let token = CancellationToken()

    let start = Task.detached { try preview.start(shouldContinue: { token.isActive }) }
    camera.waitUntilStarted()
    token.cancel()
    do {
        try await start.value
        Issue.record("preview start should be cancelled")
    } catch is CameraCaptureError {
    }
    #expect(camera.stops == 1)
    #expect(!preview.isRunning)
}

private final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isActive: Bool { lock.withLock { !cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}
