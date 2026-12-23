import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppSettings.self) var settings
    @Environment(MotionLight.self) var light
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library
    @Environment(\.scenePhase) var phase
    @State private var showMenu = false
    @State private var showShelf = false
    @State private var poweredOn = false
    @State private var inner = false
    @State private var playing: PlayRequest?
    /// The camcorder at your eye, the picture filling the phone: where the app opens.
    @State private var finderUp = UserDefaults.standard.object(forKey: "finderUp") as? Bool ?? true

    var body: some View {
        GeometryReader { geo in
            let isInner = settings.isInner(geo.size)
            ZStack {
                Backdrop()
                if finderUp {
                    FullFinder(close: { setFinder(false) }, showMenu: { showMenu = true })
                        .background(Color.black.ignoresSafeArea())
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                } else if isInner {
                    InnerLayout(size: geo.size, showMenu: { showMenu = true }, lookThrough: { setFinder(true) })
                        .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        CamcorderView(showMenu: { showMenu = true }, lookThrough: { setFinder(true) })
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                        ShelfPeek { cam.openShelf(.tapes) }
                            .frame(height: geo.size.width > geo.size.height ? 0 : 74)
                            .opacity(geo.size.width > geo.size.height ? 0 : 1)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: isInner)
            .onChange(of: geo.size) { _, _ in updateOrientation() }
            .onAppear { inner = isInner }
            .onChange(of: isInner) { _, v in
                inner = v
                if v, !finderUp { showShelf = false }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showMenu) { SettingsView() }
        .sheet(isPresented: $showShelf) {
            LibraryView(camera: { showShelf = false })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.charcoal)
        }
        .fullScreenCover(item: $playing) { PlaybackView(request: $0) }
        .onChange(of: cam.wantsPlay) { _, want in
            guard let tape = want else { return }
            cam.wantsPlay = nil
            showShelf = false
            // PLAY on the camcorder: its newest video first.
            playing = PlayRequest(tape: tape, clip: tape.clips.last?.id, television: true)
        }
        .onChange(of: cam.wantsShelf) { _, want in
            guard want else { return }
            cam.wantsShelf = false
            if !inner || finderUp { showShelf = true }
        }
        .task {
            guard !poweredOn else { return }
            poweredOn = true
            updateOrientation()
            MovieMaker.clearLeftovers()
            Task { await library.recoverStrays() }
            // Under test there's nobody to ask for the camera.
            if NSClassFromString("XCTestCase") == nil { await cam.powerOn() }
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
                library.save()
            default: break
            }
        }
    }

    private func setFinder(_ up: Bool) {
        UserDefaults.standard.set(up, forKey: "finderUp")
        if UIAccessibility.isReduceMotionEnabled {
            finderUp = up
        } else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { finderUp = up }
        }
    }

    private func updateOrientation() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if let o = scene?.effectiveGeometry.interfaceOrientation { cam.setInterfaceOrientation(o) }
    }
}

/// The opened Duo: the shelf on one side, the camcorder on the other, on one table.
private struct InnerLayout: View {
    let size: CGSize
    let showMenu: () -> Void
    let lookThrough: () -> Void

    var body: some View {
        let wide = size.width >= size.height * 0.95
        if wide {
            HStack(spacing: 0) {
                LibraryView()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(14)
                    .frame(width: size.width * 0.44)
                CamcorderView(showMenu: showMenu, lookThrough: lookThrough)
                    .padding(14)
            }
        } else {
            VStack(spacing: 0) {
                LibraryView()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(14)
                    .frame(height: size.height * 0.4)
                CamcorderView(showMenu: showMenu, lookThrough: lookThrough)
                    .padding(14)
            }
        }
    }
}

/// The top of the tape shelf, just in reach below the camcorder. Tap it or pull it up.
private struct ShelfPeek: View {
    @Environment(TapeLibrary.self) var library
    let open: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ShelfBack()
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(library.tapes.filter { $0.format != .pocket && !$0.isDraft }.prefix(14)) { t in
                        CassetteSpine(tape: t)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .offset(y: 108)
                WoodPlank()
                    .frame(height: 14)
                    .offset(y: -geo.size.height + 14)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .gesture(DragGesture(minimumDistance: 12).onEnded { g in
                if g.translation.height < -20 { open() }
            })
            .accessibilityElement()
            .accessibilityLabel("Tape shelf")
            .accessibilityAddTraits(.isButton)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .ignoresSafeArea(edges: .bottom)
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
