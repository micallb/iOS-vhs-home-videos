import SwiftUI
import UIKit

/// The sliders for how strongly a look goes on.
struct LookSliders: View {
    @Binding var tweaks: LookTweaks
    var showStamp = true

    var body: some View {
        slider("Tape wear", value: $tweaks.wear, range: 0...2)
        slider("Colour bleed", value: $tweaks.bleed, range: 0...2)
        slider("Softness", value: $tweaks.softness, range: 0...2)
        slider("Colour", value: $tweaks.colour, range: 0...2)
        slider("Warmth", value: $tweaks.warmth, range: -1...1)
        if showStamp {
            Toggle("Date in the corner", isOn: $tweaks.stamp)
        }
        Button("Back to how the machine had it") {
            let stamp = tweaks.stamp
            tweaks = LookTweaks()
            tweaks.stamp = stamp
        }
        .disabled(tweaks.wear == 1 && tweaks.bleed == 1 && tweaks.softness == 1 && tweaks.colour == 1 && tweaks.warmth == 0)
    }

    private func slider(_ name: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text(String(format: "%.0f%%", (value.wrappedValue.isFinite ? value.wrappedValue : 0) * 100))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
                .accessibilityLabel(name)
        }
    }
}

/// Changes the look of clips already shot: another format, the sliders, or the original
/// as the camera saw it. Nothing is re-made: the look goes on as the clip plays.
struct LookEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    let clips: [Clip]
    @State private var look = ClipLook()
    @State private var still: UIImage?
    @State private var shown: UIImage?
    @State private var preview = LookPreview()
    @State private var ready = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack {
                        Color.black
                        if let img = look.format == nil ? still : (shown ?? still) {
                            Image(uiImage: img).resizable().scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    Picker("Look", selection: $look.format) {
                        Text("Original").tag(TapeFormat?.none)
                        ForEach(TapeFormat.allCases) { f in
                            Text(f.legend).tag(TapeFormat?.some(f))
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                if look.format != nil {
                    Section {
                        LookSliders(tweaks: $look.tweaks)
                    }
                }
            }
            .navigationTitle(clips.count == 1 ? "Look" : "Look for \(clips.count) videos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        library.changeLook(clips.map(\.id), to: look)
                        dismiss()
                    }
                    .disabled(!ready)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            guard let first = clips.first else { return }
            look = first.currentLook
            ready = true
            if let url = library.originalURL(of: first) {
                still = await preview.load(url)
                redraw()
            }
        }
        .onChange(of: look) { _, _ in redraw() }
    }

    private func redraw() {
        guard still != nil, look.format != nil, let date = clips.first?.recordedAt else { return }
        preview.render(look, date: date) { img in
            if let img { shown = img }
        }
    }
}

/// The look new videos get on the machine in your hand, seen live as you change it.
struct LiveLookSection: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        @Bindable var c = cam
        Section {
            ViewfinderScreen(renderer: cam.renderer)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .listRowInsets(EdgeInsets())
            LookSliders(tweaks: $c.tweaks, showStamp: false)
            Toggle("Date in the corner", isOn: $c.dateStamp)
        } header: {
            Text("\(cam.format.legend) look on new videos")
        } footer: {
            Text("Videos are kept as the camera's original, at full quality. The look goes on as they play, can be changed any time, and is only baked in when you save a video out with it.")
        }
    }
}
