import AVFoundation
import CoreMotion
import Observation
import UIKit

/// The machine in your hand: what it's set to and what it's doing. The UI reads this;
/// the camera thread reads `look`.
@Observable
final class Camcorder {
    enum Access { case unknown, granted, denied }

    var format: TapeFormat {
        didSet {
            look.update { $0.format = format }
            UserDefaults.standard.set(format.rawValue, forKey: "format")
        }
    }
    var dateStamp: Bool {
        didSet {
            look.update { $0.stampOn = dateStamp }
            UserDefaults.standard.set(dateStamp, forKey: "dateStamp")
        }
    }
    private(set) var position: AVCaptureDevice.Position = .back
    private(set) var cameraAccess: Access = .unknown
    private(set) var micAccess: Access = .unknown
    /// Frames are flowing into the viewfinder.
    private(set) var live = false
    /// No camera or no GPU (the simulator, or a broken device).
    private(set) var broken = false

    @ObservationIgnored let camera = CameraController()
    @ObservationIgnored let renderer = LookRenderer()
    @ObservationIgnored let look = LookBox()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let motionQueue = OperationQueue()
    @ObservationIgnored private var orientation: UIInterfaceOrientation = .portrait
    @ObservationIgnored private var wired = false

    init() {
        let d = UserDefaults.standard
        format = d.string(forKey: "format").flatMap(TapeFormat.init(rawValue:)) ?? .vhsc
        dateStamp = d.object(forKey: "dateStamp") == nil ? true : d.bool(forKey: "dateStamp")
        let f = format, s = dateStamp
        look.update {
            $0.format = f
            $0.stampOn = s
        }
        motionQueue.maxConcurrentOperationCount = 1
    }

    /// Asks for the camera (and mic) if needed, then starts the viewfinder.
    @MainActor func powerOn() async {
        guard renderer != nil else {
            broken = true
            return
        }
        let video = await CameraController.access(.video)
        cameraAccess = video ? .granted : .denied
        guard video else { return }
        let audio = await CameraController.access(.audio)
        micAccess = audio ? .granted : .denied
        wire()
        camera.setOrientation(orientation)
        camera.configure(position: position, audio: audio) { [weak self] found in
            guard let self else { return }
            self.broken = !found
            guard found else { return }
            self.camera.start()
            self.live = true
        }
        startMotion()
    }

    @MainActor func sleep() {
        camera.stop()
        motion.stopGyroUpdates()
        live = false
    }

    @MainActor func wake() {
        guard cameraAccess == .granted, !broken else { return }
        camera.start()
        startMotion()
        live = true
    }

    /// Front camera for shooting yourself, back camera for everything else.
    @MainActor func flipCamera() {
        guard cameraAccess == .granted else { return }
        position = position == .back ? .front : .back
        camera.configure(position: position, audio: micAccess == .granted) { [weak self] found in
            if !found { self?.broken = true }
        }
    }

    @MainActor func setInterfaceOrientation(_ o: UIInterfaceOrientation) {
        guard o != .unknown, o != orientation else { return }
        orientation = o
        camera.setOrientation(o)
        if motion.isGyroActive {
            motion.stopGyroUpdates()
            startMotion()
        }
    }

    private func wire() {
        guard !wired, let renderer else { return }
        wired = true
        let look = self.look
        camera.onVideo = { sample in
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { return }
            renderer.render(pb, input: look.current)
        }
    }

    /// Panning speed feeds the pocket camera's rolling shutter.
    private func startMotion() {
        guard motion.isGyroAvailable, !motion.isGyroActive else { return }
        motion.gyroUpdateInterval = 1.0 / 60.0
        let look = self.look
        let o = orientation
        motion.startGyroUpdates(to: motionQueue) { data, _ in
            guard let r = data?.rotationRate else { return }
            // Pans turn the phone about its long axis in portrait, its short axis in landscape.
            let rate: Double
            switch o {
            case .landscapeLeft: rate = -r.x
            case .landscapeRight: rate = r.x
            default: rate = r.y
            }
            let skew = Float(rate * 22)
            look.update { $0.skew = skew.isFinite ? skew : 0 }
        }
    }
}
