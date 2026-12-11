import CoreGraphics
import Foundation
import Testing
@testable import HeyMacEngine

private final class RestartableCamera: FrameSource, @unchecked Sendable {
    private let lock = NSLock()
    private var startError: Error?
    private var startCount = 0
    private var stopCount = 0

    var starts: Int { lock.withLock { startCount } }
    var stops: Int { lock.withLock { stopCount } }

    func failNextStart() {
        lock.withLock { startError = CameraCaptureError.noCameraDevice }
    }

    func start() throws {
        let error = lock.withLock { () -> Error? in
            startCount += 1
            defer { startError = nil }
            return startError
        }
        if let error { throw error }
    }

    func stop() {
        lock.withLock { stopCount += 1 }
    }

    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? { nil }
}

@Test func cameraPreviewStartsAFreshCaptureAfterEveryStop() throws {
    let camera = RestartableCamera()
    let preview = CameraPreview(camera: camera)

    try preview.start()
    preview.stop()
    try preview.start()
    preview.stop()

    #expect(camera.starts == 2)
    #expect(camera.stops == 2)
}

@Test func missingCameraCanBeRetriedWithoutAStalePreviewOwner() {
    let camera = RestartableCamera()
    let preview = CameraPreview(camera: camera)
    camera.failNextStart()

    #expect(throws: CameraCaptureError.self) { try preview.start() }
    #expect(!preview.isRunning)
    #expect(throws: Never.self) { try preview.start() }

    #expect(camera.starts == 2)
    #expect(camera.stops == 1)
    preview.stop()
}

@Test func firstFrameTimeoutHasAnActionableDescription() {
    let error = CameraCaptureError.firstFrameTimedOut

    #expect(error.localizedDescription == "The camera started but did not provide a frame.")
}
