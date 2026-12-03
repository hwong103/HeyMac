import Testing
import CoreGraphics
import CryptoKit
import Foundation
import HeyMacCore
@testable import HeyMacEngine

private final class VerifierTestKeyProvider: SymmetricKeyProviding {
    func fetchOrCreateKey() throws -> SymmetricKey { SymmetricKey(data: Data(repeating: 7, count: 32)) }
}

private final class VerifierTestDetector: FaceDetecting {
    func detectLargestFace(in image: CGImage) throws -> DetectedFace {
        DetectedFace(
            boundingBox: CGRect(x: 2, y: 2, width: 6, height: 6),
            landmarks: [CGPoint(x: 3, y: 4), CGPoint(x: 7, y: 4), CGPoint(x: 5, y: 5), CGPoint(x: 4, y: 7), CGPoint(x: 6, y: 7)]
        )
    }
}

private final class VerifierTestEmbedder: FaceEmbedding_Provider {
    func embedding(for face: DetectedFace, in frame: RGBAImage) throws -> FaceEmbedding {
        FaceEmbedding(vector: [1, 0, 0])
    }
}

private final class VerifierTestClassifier: LivenessChecking {
    func liveness(for face: DetectedFace, in frame: RGBAImage) throws -> LivenessResult {
        LivenessResult(isLive: true, confidence: 0.99)
    }
}

private final class CancellationDuringCameraStart: FrameSource {
    private(set) var startRequested = false
    private(set) var sessionStarted = false
    private(set) var stopped = false

    func start() throws {
        startRequested = true
        sessionStarted = true
    }

    func start(shouldContinue: () -> Bool) throws {
        startRequested = true
        guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
        sessionStarted = true
    }

    func stop() { stopped = true }
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? { nil }
}

@Test func cancellationDuringCameraStartupDoesNotStartCapture() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SecureStore(keyProvider: VerifierTestKeyProvider(), directory: directory)
    let pipeline = VerificationPipeline(
        detector: VerifierTestDetector(), embedder: VerifierTestEmbedder(), classifier: VerifierTestClassifier(), store: store
    )
    let image = makeTestImage()
    try pipeline.enroll(images: [image])
    let camera = CancellationDuringCameraStart()
    let verifier = FaceVerifier(camera: camera, pipeline: pipeline)
    var checks = 0

    let outcome = verifier.run(timeout: 1, keepGoing: {
        checks += 1
        return checks < 2
    })

    #expect(camera.startRequested)
    #expect(!camera.sessionStarted)
    #expect(!camera.stopped)
    #expect(!outcome.matched)
    #expect(outcome.failure == nil)
}
