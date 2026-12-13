import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppSettings.self) var settings
    @Environment(MotionLight.self) var light
    @Environment(Camcorder.self) var cam
    @Environment(\.scenePhase) var phase
    @State private var showMenu = false
    @State private var poweredOn = false

    var body: some View {
        GeometryReader { geo in
            let inner = settings.isInner(geo.size)
            ZStack {
                Backdrop()
                CamcorderView(showMenu: { showMenu = true })
                    .frame(maxWidth: inner ? min(geo.size.width, 900) : .infinity,
                           maxHeight: inner ? min(geo.size.height, 900) : .infinity)
                    .padding(inner ? 28 : 8)
            }
            .animation(.easeInOut(duration: 0.25), value: inner)
            .onChange(of: geo.size) { _, _ in updateOrientation() }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showMenu) { SettingsView() }
        .task {
            guard !poweredOn else { return }
            poweredOn = true
            updateOrientation()
            await cam.powerOn()
        }
        .onAppear { if settings.motionLighting { light.start() } }
        .onChange(of: phase) { _, p in
            switch p {
            case .active:
                if settings.motionLighting { light.start() }
                updateOrientation()
                if poweredOn { cam.wake() }
            case .background:
                light.stop()
                cam.sleep()
                settings.save()
            default: break
            }
        }
    }

    private func updateOrientation() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if let o = scene?.effectiveGeometry.interfaceOrientation { cam.setInterfaceOrientation(o) }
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
