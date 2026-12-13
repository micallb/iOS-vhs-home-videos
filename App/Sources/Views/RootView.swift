import SwiftUI

struct RootView: View {
    @Environment(AppSettings.self) var settings
    @Environment(MotionLight.self) var light
    @Environment(\.scenePhase) var phase

    var body: some View {
        GeometryReader { geo in
            let inner = settings.isInner(geo.size)
            ZStack {
                Backdrop()
                CamcorderBody(inner: inner)
                    .padding(inner ? 28 : 14)
            }
            .animation(.easeInOut(duration: 0.25), value: inner)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear { if settings.motionLighting { light.start() } }
        .onChange(of: phase) { _, p in
            switch p {
            case .active: if settings.motionLighting { light.start() }
            case .background:
                light.stop()
                settings.save()
            default: break
            }
        }
    }
}

/// What everything sits on. One surface across the whole window, so the opened Duo
/// reads as one table with no seam at the hinge.
struct Backdrop: View {
    var body: some View {
        Color(white: 0.06)
            .overlay {
                if let skin = Skin.image("backdrop") {
                    Image(uiImage: skin).resizable().scaledToFill()
                } else {
                    RadialGradient(colors: [Color(white: 0.16), Color(white: 0.04)],
                                   center: .init(x: 0.3, y: 0.2), startRadius: 0, endRadius: 900)
                        .grain(0.08)
                }
            }
            .clipped()
            .ignoresSafeArea()
    }
}

/// The camcorder's flip-out screen, switched off until the camera is wired up.
struct CamcorderBody: View {
    let inner: Bool
    @Environment(MotionLight.self) var light

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1), h = max(geo.size.height, 1)
            let screenW = min(w * 0.92, h * 0.92 * 4 / 3)
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.09)],
                                         startPoint: .top, endPoint: .bottom))
                    .grain(0.12)
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .black.opacity(0.5)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(red: 0.03, green: 0.04, blue: 0.045))
                    .overlay(
                        LinearGradient(colors: [.white.opacity(0.10), .clear, .white.opacity(0.03)],
                                       startPoint: UnitPoint(x: 0.1 + light.tilt.x * 0.2, y: 0),
                                       endPoint: UnitPoint(x: 0.9, y: 1 + light.tilt.y * 0.2))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(width: screenW * 0.9, height: screenW * 0.9 * 3 / 4)
            }
            .frame(width: w, height: h)
        }
    }
}
