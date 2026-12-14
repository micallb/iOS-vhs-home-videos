import AVFoundation
import UIKit

/// The capture side: one AVCaptureSession with the camera (front or back, 4:3, 30 fps)
/// and the microphone. Frames arrive on `videoQueue`, sound on `audioQueue`.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let videoQueue = DispatchQueue(label: "homegrain.video", qos: .userInteractive)
    let audioQueue = DispatchQueue(label: "homegrain.audio", qos: .userInitiated)
    private let sessionQueue = DispatchQueue(label: "homegrain.session")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var orientation: AVCaptureVideoOrientation = .portrait
    private var position: AVCaptureDevice.Position = .back
    /// The angle that keeps the picture upright on the screen it's shown on, from the
    /// system's rotation coordinator (session queue). nil: fall back on `orientation`.
    private var rotation: CGFloat?
    /// Main thread only: the coordinator follows this camera on this window's screen.
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?
    private var watchedDevice: AVCaptureDevice?

    /// Set before `start()`; called on the capture queues.
    var onVideo: ((CMSampleBuffer) -> Void)?
    var onAudio: ((CMSampleBuffer) -> Void)?

    /// Asks only when iOS hasn't been asked yet; never touches the device without consent.
    static func access(_ type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: type)
        default: return false
        }
    }

    static func isAuthorized(_ type: AVMediaType) -> Bool {
        AVCaptureDevice.authorizationStatus(for: type) == .authorized
    }

    /// Sets up (or switches) the camera. `done` runs on the main queue with whether a camera was found.
    func configure(position: AVCaptureDevice.Position, audio: Bool, done: @escaping (Bool) -> Void) {
        sessionQueue.async { [self] in
            guard Self.isAuthorized(.video) else {
                DispatchQueue.main.async { done(false) }
                return
            }
            self.position = position
            session.beginConfiguration()
            if session.canSetSessionPreset(.inputPriority) { session.sessionPreset = .inputPriority }
            var found = false
            if let old = videoInput {
                session.removeInput(old)
                videoInput = nil
            }
            if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
                ?? AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
                videoInput = input
                Self.choose43Format(device)
                found = true
                DispatchQueue.main.async { [weak self] in self?.watchRotation(device) }
            }
            if audio, audioInput == nil, Self.isAuthorized(.audio),
               let mic = AVCaptureDevice.default(for: .audio),
               let input = try? AVCaptureDeviceInput(device: mic),
               session.canAddInput(input) {
                session.addInput(input)
                audioInput = input
            }
            if !session.outputs.contains(videoOutput), session.canAddOutput(videoOutput) {
                videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                videoOutput.alwaysDiscardsLateVideoFrames = true
                videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
                session.addOutput(videoOutput)
            }
            if audioInput != nil, !session.outputs.contains(audioOutput), session.canAddOutput(audioOutput) {
                audioOutput.setSampleBufferDelegate(self, queue: audioQueue)
                session.addOutput(audioOutput)
            }
            applyConnection()
            session.commitConfiguration()
            DispatchQueue.main.async { done(found) }
        }
    }

    func start() {
        sessionQueue.async { [self] in
            guard Self.isAuthorized(.video), videoInput != nil, !session.isRunning else { return }
            session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Keeps frames upright for the way the screen is turned.
    func setOrientation(_ o: UIInterfaceOrientation) {
        let v: AVCaptureVideoOrientation
        switch o {
        case .landscapeLeft: v = .landscapeLeft
        case .landscapeRight: v = .landscapeRight
        case .portraitUpsideDown: v = .portraitUpsideDown
        default: v = .portrait
        }
        sessionQueue.async { [self] in
            orientation = v
            applyConnection()
        }
        // The window may have moved to the other screen (folded or opened): follow it.
        if let d = watchedDevice { watchRotation(d) }
    }

    /// Main thread. The inner and cover screens of a foldable don't sit the same way round
    /// to the camera, so which way the interface is turned isn't enough to know which way
    /// is up. The rotation coordinator knows how the camera is mounted relative to the
    /// screen the window is on, and how the phone is held.
    private func watchRotation(_ device: AVCaptureDevice) {
        rotationWatch?.invalidate()
        rotationWatch = nil
        coordinator = nil
        watchedDevice = device
        guard let layer = Self.windowLayer() else {
            sessionQueue.async { [self] in
                rotation = nil
                applyConnection()
            }
            return
        }
        let c = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        coordinator = c
        rotationWatch = c.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] c, _ in
            let a = c.videoRotationAngleForHorizonLevelPreview
            guard let self else { return }
            self.sessionQueue.async {
                self.rotation = a.isFinite ? a : nil
                self.applyConnection()
            }
        }
    }

    private static func windowLayer() -> CALayer? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return (scene?.keyWindow ?? scene?.windows.first)?.layer
    }

    /// Optical/digital zoom on the device itself, clamped to what it supports.
    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [self] in
            guard factor.isFinite, let device = videoInput?.device else { return }
            let hi = min(device.activeFormat.videoMaxZoomFactor, 6)
            let z = max(device.minAvailableVideoZoomFactor, min(factor, hi))
            guard z.isFinite, (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = z
            device.unlockForConfiguration()
        }
    }

    private func applyConnection() {
        guard let c = videoOutput.connection(with: .video) else { return }
        if let r = rotation, c.isVideoRotationAngleSupported(r) {
            c.videoRotationAngle = r
        } else if c.isVideoOrientationSupported {
            c.videoOrientation = orientation
        }
        if c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = position == .front
        }
    }

    /// The 4:3 format closest to 1920x1440 that runs at 30 fps, then locked to 30 fps.
    private static func choose43Format(_ device: AVCaptureDevice) {
        func dims(_ f: AVCaptureDevice.Format) -> CMVideoDimensions {
            CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        }
        let candidates = device.formats.filter { f in
            let d = dims(f)
            guard d.width > 0, d.height > 0 else { return false }
            let ratio = Double(d.width) / Double(d.height)
            return abs(ratio - 4.0 / 3.0) < 0.01 && d.width >= 960 && d.width <= 2016
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
        }.sorted { dims($0).width < dims($1).width }
        // As big as the sensor gives at 4:3 and 30 fps (up to about 2K): the original is kept
        // at full quality, and every look is made from it.
        let pick = candidates.first { dims($0).width >= 1920 } ?? candidates.last
        guard (try? device.lockForConfiguration()) != nil else { return }
        if let pick { device.activeFormat = pick }
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
            let thirty = CMTime(value: 1, timescale: 30)
            device.activeVideoMinFrameDuration = thirty
            device.activeVideoMaxFrameDuration = thirty
        }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        device.unlockForConfiguration()
    }

    // MARK: Delegates

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput {
            onVideo?(sampleBuffer)
        } else {
            onAudio?(sampleBuffer)
        }
    }
}
