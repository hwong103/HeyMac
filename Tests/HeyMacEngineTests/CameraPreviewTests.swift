import CoreGraphics
import Foundation
import Testing
@testable import HeyMacEngine

private final class GateCamera: FrameSource, @unchecked Sendable {
    private let lock = NSLock()
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private var startCount = 0
    private var stopCount = 0

    var starts: Int { lock.withLock { startCount } }
    var stops: Int { lock.withLock { stopCount } }

    func start(shouldContinue: () -> Bool) throws {
        lock.withLock { startCount += 1 }
        entered.signal()
        release.wait()
        guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
    }

    func stop() { lock.withLock { stopCount += 1 } }
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? { nil }
    func start() throws { try start(shouldContinue: { true }) }
}

private final class PreviewTestCamera: FrameSource, @unchecked Sendable {
    private let lock = NSLock()
    var startError: Error?
    private var startCount = 0
    private var stopCount = 0
    var starts: Int { lock.withLock { startCount } }
    var stops: Int { lock.withLock { stopCount } }

    func start() throws {
        lock.withLock { startCount += 1 }
        if let startError { throw startError }
    }
    func stop() { lock.withLock { stopCount += 1 } }
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? { nil }
}

private final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isActive: Bool { lock.withLock { !cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

@Test func cancelledPreviewStartWaitsForCaptureRelease() async throws {
    let camera = GateCamera()
    let preview = CameraPreview(camera: camera)
    let token = CancellationToken()

    let start = Task.detached { try preview.start(shouldContinue: { token.isActive }) }
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async {
            camera.entered.wait()
            continuation.resume()
        }
    }
    token.cancel()
    let stopTask = Task.detached { preview.stop() }
    camera.release.signal()
    do {
        try await start.value
        Issue.record("start should cancel")
    } catch is CameraCaptureError {
    }
    await stopTask.value
    #expect(camera.stops == 1)
    #expect(!preview.isRunning)
}

@Test func failedPreviewStartDoesNotStopThenStopAgain() {
    let camera = PreviewTestCamera()
    camera.startError = CameraCaptureError.noCameraDevice
    let preview = CameraPreview(camera: camera)

    #expect(throws: CameraCaptureError.self) { try preview.start() }
    preview.stop()
    #expect(camera.starts == 1)
    #expect(camera.stops == 1)
    #expect(!preview.isRunning)
}
