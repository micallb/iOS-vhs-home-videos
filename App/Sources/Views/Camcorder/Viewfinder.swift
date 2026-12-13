import SwiftUI
import UIKit
import QuartzCore

/// The flip-out LCD: the renderer draws straight into this layer from the video queue.
struct ViewfinderScreen: UIViewRepresentable {
    let renderer: LookRenderer?

    func makeUIView(context: Context) -> MetalLayerView {
        let v = MetalLayerView()
        v.metalLayer.device = renderer?.device
        renderer?.layer = v.metalLayer
        return v
    }

    func updateUIView(_ v: MetalLayerView, context: Context) {
        if let renderer, renderer.layer !== v.metalLayer {
            v.metalLayer.device = renderer.device
            renderer.layer = v.metalLayer
        }
    }
}

final class MetalLayerView: UIView {
    let metalLayer = CAMetalLayer()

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
    let width: CGFloat
    @State private var blink = true
    private let timer = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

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
                VStack {
                    HStack {
                        PixelText("STBY", dot: dot)
                        Spacer()
                        if cam.micAccess == .denied {
                            PixelText("MIC OFF", dot: dot, color: blink ? .white : .white.opacity(0.35))
                                .onTapGesture { openSettings() }
                        }
                    }
                    Spacer()
                }
                .padding(dot * 6)
            }
        }
        .onReceive(timer) { _ in blink.toggle() }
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
