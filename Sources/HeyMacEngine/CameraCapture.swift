import AVFoundation
import CoreImage
import Foundation

public struct CameraChoice: Equatable {
    public let uniqueID: String
    public let isExternal: Bool
}

public enum CameraSelection {
    /// Resolve a saved preference first, then prefer an external camera when the internal one is unavailable.
    public static func choose(_ cameras: [CameraChoice], preferredID: String?, clamshell: Bool) -> CameraChoice? {
        if let preferredID, let preferred = cameras.first(where: { $0.uniqueID == preferredID }) { return preferred }
        if clamshell, let external = cameras.first(where: \.isExternal) { return external }
        return cameras.first
    }
}

public protocol FrameSource: AnyObject {
    func start() throws
    func start(shouldContinue: () -> Bool) throws
    func stop()
    /// The newest available frame, if its sequence number is greater than `sequence`.
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)?
}

public extension FrameSource {
    func start(shouldContinue: () -> Bool) throws {
        guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
        try start()
    }
}

public enum CameraCaptureError: LocalizedError {
    case noCameraDevice
    case inputCreationFailed
    case outputCreationFailed
    case captureCancelled
    case firstFrameTimedOut

    public var errorDescription: String? {
        switch self {
        case .noCameraDevice:
            return "No camera was found."
        case .inputCreationFailed:
            return "The selected camera could not be opened."
        case .outputCreationFailed:
            return "The camera did not provide a video stream."
        case .captureCancelled:
            return "Camera startup was cancelled."
        case .firstFrameTimedOut:
            return "The camera started but did not provide a frame."
        }
    }
}

/// Owns the camera for a visible setup preview. SetupFlow stops and awaits this owner before
/// handing the shared camera to an enrollment or verification worker.
public final class CameraPreview: @unchecked Sendable {
    private let camera: FrameSource
    private let lock = NSLock()
    private var owning = false
    private var running = false

    public init(camera: FrameSource) {
        self.camera = camera
    }

    public var isRunning: Bool {
        lock.withLock { running }
    }

    public func start(shouldContinue: () -> Bool = { true }) throws {
        guard lock.withLock({ !owning }) else { return }
        lock.withLock { owning = true; running = true }
        do {
            try camera.start(shouldContinue: shouldContinue)
            guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
        } catch {
            stop()
            throw error
        }
    }

    public func stop() {
        let shouldStop = lock.withLock { () -> Bool in
            guard owning else { return false }
            owning = false
            running = false
            return true
        }
        if shouldStop { camera.stop() }
    }
}

/// On-demand camera: runs only while a verification or enrollment needs frames, so the
/// camera light is off the rest of the time. Frames from the first `warmup` seconds are
/// dropped — a webcam's auto-exposure starts dark, and those frames made bad enrollments.
public final class CameraCapture: NSObject, FrameSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "heymac.camera")
    private let ciContext = CIContext()
    // Two locks on purpose: stopRunning() waits for in-flight delegate callbacks, so the
    // lock the callback takes (frameLock) must never be held across start/stop.
    private let sessionLock = NSLock()
    private let frameLock = NSLock()
    private let warmup: TimeInterval
    private let firstFrameTimeout: TimeInterval
    private let settings: EngineSettings
    private let minFrameInterval: TimeInterval = 0.1
    private var startedAt = Date.distantFuture
    private var lastConverted = Date.distantPast
    private var latest: (image: CGImage, sequence: Int)?
    private var sequence = 0

    public init(
        warmup: TimeInterval = 0.4,
        firstFrameTimeout: TimeInterval = 2,
        settings: EngineSettings = EngineSettings()
    ) {
        self.warmup = warmup
        self.firstFrameTimeout = firstFrameTimeout
        self.settings = settings
    }

    public func start() throws {
        try start(shouldContinue: { true })
    }

    public func start(shouldContinue: () -> Bool) throws {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
        if session.isRunning { session.stopRunning() }
        resetSessionTopology()

        var device = try waitForDevice(shouldContinue: shouldContinue)
        try configure(device)
        frameLock.withLock {
            latest = nil
            startedAt = Date()
            lastConverted = .distantPast
        }
        guard shouldContinue() else {
            stopRunningLocked()
            throw CameraCaptureError.captureCancelled
        }
        session.startRunning()

        do {
            try waitForFirstFrame(shouldContinue: shouldContinue)
        } catch CameraCaptureError.firstFrameTimedOut {
            // A dock wake can leave the first session object connected but unable to
            // deliver samples. Rebuild once with a freshly discovered device before
            // surfacing failure, so the next user action is not required.
            stopRunningLocked()
            resetSessionTopology()
            do {
                device = try waitForDevice(shouldContinue: shouldContinue)
                try configure(device)
                frameLock.withLock {
                    latest = nil
                    startedAt = Date()
                    lastConverted = .distantPast
                }
                guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
                session.startRunning()
                try waitForFirstFrame(shouldContinue: shouldContinue)
            } catch {
                stopRunningLocked()
                throw error
            }
        } catch {
            stopRunningLocked()
            throw error
        }
    }

    private func waitForDevice(shouldContinue: () -> Bool) throws -> AVCaptureDevice {
        if let discovered = discoveredDevice() { return discovered }

        // Give dock-attached cameras a bounded window to re-enumerate after wake.
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
            Thread.sleep(forTimeInterval: 0.15)
            if let discovered = discoveredDevice() { return discovered }
        }
        guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
        throw CameraCaptureError.noCameraDevice
    }

    private func waitForFirstFrame(shouldContinue: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(firstFrameTimeout)
        while Date() < deadline {
            guard shouldContinue() else { throw CameraCaptureError.captureCancelled }
            if frameLock.withLock({ latest != nil }) { return }
            Thread.sleep(forTimeInterval: 0.03)
        }
        throw CameraCaptureError.firstFrameTimedOut
    }

    /// Every capture run gets a new device input and data output. Keeping either object
    /// across sleep, clamshell, or USB reconnects can leave the session "running" without
    /// samples because AVFoundation may retain a stale device connection.
    private func resetSessionTopology() {
        session.beginConfiguration()
        for case let output as AVCaptureVideoDataOutput in session.outputs {
            output.setSampleBufferDelegate(nil, queue: nil)
        }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        session.commitConfiguration()
    }

    private func discoveredDevice() -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified)
        let choices = discovery.devices.map { CameraChoice(uniqueID: $0.uniqueID, isExternal: $0.deviceType == .external) }
        let clamshell = discovery.devices.allSatisfy { $0.deviceType == .external }
        guard let choice = CameraSelection.choose(choices, preferredID: settings.preferredCameraUniqueID, clamshell: clamshell) else { return nil }
        return discovery.devices.first(where: { $0.uniqueID == choice.uniqueID })
    }

    private func configure(_ device: AVCaptureDevice) throws {
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            throw CameraCaptureError.inputCreationFailed
        }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { throw CameraCaptureError.inputCreationFailed }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddOutput(output) else { throw CameraCaptureError.outputCreationFailed }
        session.addOutput(output)
    }

    public static var availableCameras: [(id: String, name: String, external: Bool)] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified)
            .devices.map { ($0.uniqueID, $0.localizedName, $0.deviceType == .external) }
    }

    public func stop() {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        stopRunningLocked()
    }

    private func stopRunningLocked() {
        if session.isRunning { session.stopRunning() }
        frameLock.withLock {
            latest = nil
            startedAt = .distantFuture
        }
    }

    public func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? {
        frameLock.withLock {
            guard let latest, latest.sequence > sequence else { return nil }
            return latest
        }
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        let wanted = frameLock.withLock { () -> Bool in
            let ok = now.timeIntervalSince(startedAt) >= warmup && now.timeIntervalSince(lastConverted) >= minFrameInterval
            if ok { lastConverted = now }
            return ok
        }
        guard wanted, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        frameLock.withLock {
            sequence += 1
            latest = (cgImage, sequence)
        }
    }
}
