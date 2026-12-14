import SwiftUI
import UIKit
import QuartzCore

/// The flip-out LCD: the renderer draws straight into this layer from the video queue.
struct ViewfinderScreen: UIViewRepresentable {
    let renderer: LookRenderer?

    func makeUIView(context: Context) -> MetalLayerView {
        let v = MetalLayerView()
        v.metalLayer.device = renderer?.device
        // The picture goes to whichever viewfinder came on screen last.
        v.onWindow = { [weak renderer] layer, onScreen in
            if onScreen { renderer?.claim(layer) } else { renderer?.release(layer) }
        }
        return v
    }

    func updateUIView(_ v: MetalLayerView, context: Context) {}

    static func dismantleUIView(_ v: MetalLayerView, coordinator: ()) {
        v.onWindow?(v.metalLayer, false)
        v.onWindow = nil
    }
}

final class MetalLayerView: UIView {
    let metalLayer = CAMetalLayer()
    /// Told when the view joins (true) or leaves (false) a window.
    var onWindow: ((CAMetalLayer, Bool) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindow?(metalLayer, window != nil)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.maximumDrawableCount = 3
        layer.addSublayer(metalLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        layer.addSublayer(metalLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metalLayer.contentsScale = scale
        let w = bounds.width * scale, h = bounds.height * scale
        if w.isFinite, h.isFinite, w >= 1, h >= 1 {
            metalLayer.drawableSize = CGSize(width: w.rounded(), height: h.rounded())
        }
        CATransaction.commit()
    }
}

/// What the camcorder writes over the picture on its screen (never onto the tape).
struct ViewfinderOSD: View {
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library
    let width: CGFloat
    @State private var blink = true
    @State private var battery: Float = -1
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        let dot = max(1.2, (width.isFinite ? width : 300) / 200)
        ZStack {
            if cam.cameraAccess == .denied {
                warning("CAMERA OFF", dot: dot)
                    .contentShape(Rectangle())
                    .onTapGesture { openSettings() }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Opens Settings to let the camcorder use the camera")
            } else if cam.broken {
                warning("NO CAMERA", dot: dot)
            } else if cam.live {
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        if cam.recording {
                            HStack(spacing: dot * 3) {
                                Circle().fill(Color(red: 1, green: 0.15, blue: 0.1))
                                    .frame(width: dot * 6, height: dot * 6)
                                    .opacity(blink ? 1 : 0.25)
                                PixelText("REC", dot: dot)
                            }
                        } else {
                            PixelText("STBY", dot: dot)
                        }
                        VStack(alignment: .leading, spacing: dot * 3) {
                            if cam.fader == .armed {
                                PixelText("FADER", dot: dot).opacity(blink ? 1 : 0.3)
                            }
                            if cam.night {
                                PixelText("NIGHT", dot: dot, color: Color(red: 0.6, green: 1, blue: 0.6))
                            }
                        }
                        .padding(.leading, dot * 6)
                        Spacer()
                        VStack(alignment: .trailing, spacing: dot * 3) {
                            BatteryGauge(level: battery, dot: dot)
                            if cam.micAccess == .denied {
                                PixelText("MIC OFF", dot: dot, color: blink ? .white : .white.opacity(0.35))
                                    .onTapGesture { openSettings() }
                            }
                        }
                    }
                    Spacer()
                    if cam.zooming != 0 {
                        ZoomBar(zoom: cam.zoom, maxZoom: cam.maxZoom, dot: dot)
                        Spacer()
                    }
                    if let m = cam.message {
                        PixelText(m, dot: dot * 1.3)
                            .opacity(blink ? 1 : 0.15)
                        Spacer()
                    }
                    HStack(alignment: .bottom) {
                        Spacer()
                        VStack(alignment: .trailing, spacing: dot * 3) {
                            if let left = cam.remainingMinutes {
                                PixelText("\(left)MIN", dot: dot, alignRight: true)
                            }
                            if library.loaded != nil {
                                PixelText(cam.counter.counterText, dot: dot, alignRight: true)
                            } else if cam.format != .pocket {
                                PixelText("NO TAPE", dot: dot, color: blink ? .white : .white.opacity(0.4))
                            }
                        }
                    }
                    // Keep clear of where the date sits on the tape.
                    .padding(.bottom, cam.dateStamp ? dot * 22 : 0)
                }
                .padding(dot * 6)
            }
        }
        .allowsHitTesting(cam.cameraAccess == .denied || cam.micAccess == .denied)
        .onReceive(timer) { _ in
            blink.toggle()
            battery = UIDevice.current.batteryLevel
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            battery = UIDevice.current.batteryLevel
        }
    }

    private func warning(_ text: String, dot: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.001)
            PixelText(text, dot: dot * 1.4)
                .opacity(blink ? 1 : 0.15)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

/// The viewfinder's battery symbol, from the phone's own battery.
struct BatteryGauge: View {
    let level: Float
    let dot: CGFloat

    var body: some View {
        let bars = level < 0 || !level.isFinite ? 4 : Int((max(0, min(level, 1)) * 4).rounded(.up))
        Canvas { ctx, size in
            let d = dot
            var outline = Path()
            outline.addRect(CGRect(x: 0, y: 0, width: d * 14, height: d))
            outline.addRect(CGRect(x: 0, y: d * 6, width: d * 14, height: d))
            outline.addRect(CGRect(x: 0, y: 0, width: d, height: d * 7))
            outline.addRect(CGRect(x: d * 13, y: 0, width: d, height: d * 7))
            outline.addRect(CGRect(x: d * 14, y: d * 2, width: d * 2, height: d * 3))
            var fill = Path()
            for i in 0..<bars {
                fill.addRect(CGRect(x: d * (2 + CGFloat(i) * 3), y: d * 2, width: d * 2, height: d * 3))
            }
            for (p, c) in [(outline, Color.white), (fill, bars <= 1 ? Color(red: 1, green: 0.3, blue: 0.2) : .white)] {
                ctx.fill(p.offsetBy(dx: d * 0.6, dy: d * 0.6), with: .color(.black.opacity(0.75)))
                ctx.fill(p, with: .color(c))
            }
        }
        .frame(width: dot * 17, height: dot * 8)
        .accessibilityLabel("Battery")
    }
}

/// The W–T zoom scale that shows while the rocker is held.
struct ZoomBar: View {
    let zoom: Double
    let maxZoom: Double
    let dot: CGFloat

    var body: some View {
        let span = log(max(maxZoom, 1.01))
        let z = zoom.isFinite ? max(1, min(zoom, maxZoom)) : 1
        let k = CGFloat(max(0, min(log(z) / span, 1)))
        let track = dot * 60
        HStack(spacing: dot * 3) {
            PixelText("W", dot: dot)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.85)).frame(width: track, height: dot)
                Rectangle().fill(Color.white).frame(width: max(dot * 2, track * k), height: dot * 3)
            }
            .frame(width: track, height: dot * 5)
            PixelText("T", dot: dot)
        }
        .shadow(color: .black.opacity(0.8), radius: 0, x: dot * 0.6, y: dot * 0.6)
        .accessibilityHidden(true)
    }
}
