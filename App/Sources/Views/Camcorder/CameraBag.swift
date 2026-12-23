import SwiftUI
import UIKit

/// The camera bag: every machine, laid out by the tape it takes, with the same picture
/// through each one's look at the top. Pick one and it's the camera in your hand.
struct CameraBag: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Camcorder.self) private var cam
    @Environment(AppSettings.self) private var settings
    /// On its own, or a page of the menu.
    var inSheet = true

    var body: some View {
        if inSheet {
            NavigationStack {
                page.toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
            .preferredColorScheme(.dark)
        } else {
            page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                SameScene(format: cam.format).frame(maxWidth: 560)
                ForEach(TapeFormat.allCases) { f in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(f == .pocket ? "Pocket cameras" : f.legend)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Palette.white)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 190), spacing: 12, alignment: .top)], spacing: 12) {
                            ForEach(Machine.all.filter { $0.format == f }) { card($0) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Palette.charcoal.ignoresSafeArea())
        .navigationTitle("Cameras")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ m: Machine) -> some View {
        let on = cam.machine == m
        return Button {
            guard !cam.recording, !cam.finishing, !on else { return }
            if settings.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            cam.machine = m
        } label: {
            VStack(spacing: 0) {
                MachineThumb(machine: m)
                    .frame(height: 124)
                    .shadow(color: .black.opacity(0.6), radius: 7, y: 6)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(RadialGradient(colors: [Color(white: 0.34), Color(white: 0.17)], center: UnitPoint(x: 0.4, y: 0.25),
                                               startRadius: 0, endRadius: 150))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(m.name).font(.subheadline.weight(.bold)).foregroundStyle(.black.opacity(0.85))
                        Spacer(minLength: 0)
                        if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Palette.ink) }
                    }
                    Text(m.about).font(.caption2).foregroundStyle(Palette.pencil)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                .background(Paper())
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Palette.amber : .black.opacity(0.4), lineWidth: on ? 3 : 0.5))
        }
        .buttonStyle(KeyPress())
        .disabled(cam.recording || cam.finishing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.name), \(m.about)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

extension Machine {
    var about: String {
        var parts = [String(year)]
        switch screen {
        case .lcd: parts.append(format == .pocket ? "screen" : "LCD")
        case .evfMono: parts.append("B&W finder")
        case .evfColor: parts.append("colour finder")
        }
        if nightShot { parts.append("night") }
        if controls.contains(.fade) { parts.append("fader") }
        return parts.joined(separator: ", ")
    }
}

/// One sample picture through the chosen format's look, beside itself untouched. The
/// pictures ship with the app: nobody's video, and they never go in the library.
private struct SameScene: View {
    let format: TapeFormat
    @State private var sample = 1
    @State private var made: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                frame(Skin.image("sample_\(sample)"), "As it was")
                frame(made, format.legend)
            }
            HStack {
                Text("Sample pictures").font(.caption).foregroundStyle(.white.opacity(0.6))
                Spacer()
                ForEach(1..<5) { i in
                    Button { sample = i } label: {
                        Group {
                            if let img = Skin.thumbnail("sample_\(i)", maxPixels: 120) { Image(uiImage: img).resizable().scaledToFill() }
                            else { Color.gray }
                        }
                        .frame(width: 40, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(i == sample ? Palette.amber : .clear, lineWidth: 2))
                        .frame(width: 46, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sample picture \(i)")
                    .accessibilityAddTraits(i == sample ? .isSelected : [])
                }
            }
        }
        .task(id: "\(sample)\(format.rawValue)") {
            guard let cg = Skin.image("sample_\(sample)")?.cgImage else { return }
            let look = ClipLook(format: format)
            made = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async {
                    done.resume(returning: StillLook.shared.render(cg, look: look, date: Date()))
                }
            }
        }
    }

    private func frame(_ img: UIImage?, _ name: String) -> some View {
        Color.black
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .topLeading) {
                Text(name).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.6))
                    .padding(5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sample picture, \(name)")
    }
}

/// The machine's photo if there is one, otherwise a swatch of its body.
struct MachineThumb: View {
    let machine: Machine

    var body: some View {
        Group {
            if let img = Skin.thumbnail("face_\(machine.id)", maxPixels: 420) {
                // The photo has holes where its screen and keys go: dark behind the screen.
                Image(uiImage: img).resizable().scaledToFit()
                    .background {
                        GeometryReader { g in
                            if let l = Skin.decode(FaceLayout.self, "face_\(machine.id)") {
                                let box = CGRect(origin: .zero, size: g.size)
                                if let r = CGRect(fractions: l.screen, in: box) {
                                    Rectangle().fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                                }
                                if let slot = CGRect(fractions: l.keys, in: box) {
                                    ZStack {
                                        l.panelColor
                                        if let k = Skin.thumbnail("keys_\(machine.id)", maxPixels: 420) { Image(uiImage: k).resizable().scaledToFit() }
                                    }
                                    .frame(width: slot.width, height: slot.height).offset(x: slot.minX, y: slot.minY)
                                }
                            }
                        }
                    }
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [machine.bodyTop, machine.bodyBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                    .aspectRatio(0.7, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
    }
}
