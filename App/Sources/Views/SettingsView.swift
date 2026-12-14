import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(AppSettings.self) var settings
    @Environment(MotionLight.self) var light

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                MachinePicker()
                LiveLookSection()
                Section("iPhone Duo") {
                    Picker("Layout", selection: $s.layoutMode) {
                        ForEach(LayoutMode.allCases) { Text($0.name).tag($0) }
                    }
                }
                Section("App icon") {
                    AppIconPicker()
                }
                Section("Feel") {
                    Toggle("Haptics", isOn: $s.haptics)
                    Toggle("Light follows tilt", isOn: $s.motionLighting)
                        .onChange(of: settings.motionLighting) { _, on in on ? light.start() : light.stop() }
                }
                Section {
                    LabeledContent("Version", value: Self.version)
                }
            }
            .navigationTitle("Menu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        settings.save()
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// The Home Screen icons Homegrain ships with. Each name is an app icon set in the asset
/// catalog (AppIcon-<Name>); Settings shows Skin/icon_<name>.png as its preview.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case classic = "Classic", hi8 = "Hi8", silver = "Silver", pocket = "Pocket", tape = "Tape"
    var id: String { rawValue }
    /// nil is the primary icon.
    var iconName: String? { self == .classic ? nil : "AppIcon-\(rawValue)" }
    var preview: UIImage? { Skin.thumbnail("icon_\(rawValue.lowercased())") }

    @MainActor static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.iconName == name } ?? .classic
    }
}

private struct AppIconPicker: View {
    @State private var chosen: AppIconChoice = .classic
    @State private var failed = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(AppIconChoice.allCases) { icon in
                    Button { choose(icon) } label: {
                        VStack(spacing: 6) {
                            Group {
                                if let img = icon.preview {
                                    Image(uiImage: img).resizable()
                                } else {
                                    Color.gray.opacity(0.3)
                                }
                            }
                            .frame(width: 62, height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(chosen == icon ? Color.accentColor : .white.opacity(0.12), lineWidth: chosen == icon ? 3 : 0.5))
                            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                            Text(icon.rawValue)
                                .font(.caption2.weight(chosen == icon ? .bold : .regular))
                                .foregroundStyle(chosen == icon ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(icon.rawValue) icon")
                    .accessibilityAddTraits(chosen == icon ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
        .onAppear { chosen = .current }
        .alert("Couldn't change the icon", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("iOS didn't allow it just now. Try again in a moment.")
        }
    }

    private func choose(_ icon: AppIconChoice) {
        guard icon != chosen, UIApplication.shared.supportsAlternateIcons else { return }
        let previous = chosen
        chosen = icon
        UIApplication.shared.setAlternateIconName(icon.iconName) { error in
            if error != nil {
                DispatchQueue.main.async {
                    chosen = previous
                    failed = true
                }
            }
        }
    }
}

/// The camera bag: every machine, grouped by the tape it takes.
struct MachinePicker: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        ForEach(TapeFormat.allCases, id: \.self) { f in
            Section(f == .pocket ? "Pocket cameras" : f.legend) {
                ForEach(Machine.all.filter { $0.format == f }) { m in
                    Button {
                        guard !cam.recording, !cam.finishing, cam.machine != m else { return }
                        if UIAccessibility.isReduceMotionEnabled { cam.machine = m } else {
                            withAnimation(.easeInOut(duration: 0.3)) { cam.machine = m }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            MachineThumb(machine: m)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.name).font(.headline).foregroundStyle(.primary)
                                Text(detail(m)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if cam.machine == m {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .disabled(cam.recording || cam.finishing)
                    .accessibilityAddTraits(cam.machine == m ? .isSelected : [])
                }
            }
        }
    }

    private func detail(_ m: Machine) -> String {
        var parts = [String(m.year)]
        switch m.screen {
        case .lcd: parts.append(m.format == .pocket ? "Screen" : "Flip-out LCD")
        case .evfMono: parts.append("B&W viewfinder")
        case .evfColor: parts.append("Colour viewfinder")
        }
        if m.nightShot { parts.append("Night mode") }
        if m.controls.contains(.fade) { parts.append("Fader") }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// The machine's photo if there is one, otherwise a swatch of its body.
private struct MachineThumb: View {
    let machine: Machine

    var body: some View {
        Group {
            if let img = Skin.thumbnail("face_\(machine.id)", maxPixels: 160) {
                Image(uiImage: img).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [machine.bodyTop, machine.bodyBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.black)
                            .frame(width: 22, height: 16)
                            .offset(y: -6)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
            }
        }
        .frame(width: 40, height: 52)
        .accessibilityHidden(true)
    }
}
