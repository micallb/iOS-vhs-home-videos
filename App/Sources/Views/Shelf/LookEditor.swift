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
/// as the camera saw it. The clip plays at the top the whole time with the look on, picture
/// and sound, while the settings scroll underneath. Nothing is re-made: the look goes on as
/// the clip plays.
struct LookEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    let clips: [Clip]
    @State private var look = ClipLook()
    @State private var player = LookPlayer()
    @State private var ready = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LookPlayerView(player: player)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                Form {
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
            }
            .background(Color(uiColor: .systemGroupedBackground))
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
            player.lookOverride = look
            ready = true
            // The camera rests while the clip plays, as it does for the TV.
            cam.sleep()
            await player.load(Tape(format: first.format ?? .vhsc, minutes: 60, clips: [first]), library: library)
        }
        .onChange(of: look) { _, v in player.lookOverride = v }
        .onDisappear {
            player.stop()
            cam.wake()
        }
    }
}

/// The look new videos get on the machine in your hand: a row in the menu that opens it.
struct LiveLookSection: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        Section {
            NavigationLink {
                LiveLookPage()
            } label: {
                LabeledContent("\(cam.format.legend) look", value: cam.tweaks == LookTweaks() ? "As the machine had it" : "Adjusted")
            }
        } footer: {
            Text("Videos are kept as the camera's original, at full quality. The look goes on as they play, can be changed any time, and is only baked in when you save a video out with it.")
        }
    }
}

/// The live picture pinned at the top, the look's settings scrolling under it.
struct LiveLookPage: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        @Bindable var c = cam
        VStack(spacing: 0) {
            ViewfinderScreen(renderer: cam.renderer)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
            Form {
                Section {
                    LookSliders(tweaks: $c.tweaks, showStamp: false)
                    Toggle("Date in the corner", isOn: $c.dateStamp)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("\(cam.format.legend) look")
        .navigationBarTitleDisplayMode(.inline)
    }
}
