import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(AppSettings.self) var settings
    @Environment(MotionLight.self) var light
    @Environment(Camcorder.self) var cam

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                Section {
                    NavigationLink { CameraBag(inSheet: false) } label: {
                        HStack(spacing: 14) {
                            MachineThumb(machine: cam.machine).frame(width: 40, height: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cam.machine.name).font(.headline)
                                Text("\(String(cam.machine.year)) \u{00B7} \(cam.format.legend)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Camera") }
                LiveLookSection()
                Section {
                    Button("Pass the Camera") {
                        cam.passing = true
                        settings.save()
                        dismiss()
                    }
                } footer: {
                    Text("Leaves just START/STOP, zoom and SELF on the finder while someone else films. It's to keep things simple: the phone isn't locked.")
                }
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
                StorageSection()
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

/// The Home Screen icons Homegrain ships with: the main one, and every alternate the
/// build put in Info.plist (scripts/import_skin.py adds them as they arrive). Settings
/// shows Skin/icon_<name>.png as each one's preview.
struct AppIconChoice: Identifiable, Hashable {
    /// nil is the primary icon.
    let iconName: String?
    var id: String { iconName ?? "primary" }
    /// The part after "AppIcon-", lowercased: "hi8", "tv". "classic" for the primary.
    var key: String { iconName.map { String($0.dropFirst("AppIcon-".count)).lowercased() } ?? "classic" }
    var title: String { Self.titles[key] ?? key.capitalized }
    var preview: UIImage? { Skin.thumbnail("icon_\(key)") }

    private static let titles = ["tv": "TV", "hi8": "Hi8", "minidv": "MiniDV", "nightshot": "NightShot"]
    /// The order they're shown in; any others follow alphabetically.
    private static let order = ["classic", "hi8", "silver", "pocket", "shoulder", "tape", "adapter",
                                "viewfinder", "eyecup", "lens", "tv", "night"]

    static let primary = AppIconChoice(iconName: nil)

    static var all: [AppIconChoice] {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        let alternates = (icons?["CFBundleAlternateIcons"] as? [String: Any])?.keys.map { $0 } ?? []
        let choices = [primary] + alternates.map { AppIconChoice(iconName: $0) }
        return choices.sorted { a, b in
            let ia = order.firstIndex(of: a.key) ?? Int.max, ib = order.firstIndex(of: b.key) ?? Int.max
            return ia != ib ? ia < ib : a.key < b.key
        }
    }

    @MainActor static var current: AppIconChoice {
        AppIconChoice(iconName: UIApplication.shared.alternateIconName)
    }
}

private struct AppIconPicker: View {
    @State private var chosen: AppIconChoice = .primary
    private let icons = AppIconChoice.all
    @State private var failed = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 14) {
                ForEach(icons) { icon in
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
                            Text(icon.title)
                                .font(.caption2.weight(chosen == icon ? .bold : .regular))
                                .foregroundStyle(chosen == icon ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(icon.title) icon")
                    .accessibilityAddTraits(chosen == icon ? .isSelected : [])
                }
        }
        .padding(.vertical, 6)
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

/// What the videos take up, and that they're only here.
private struct StorageSection: View {
    @Environment(TapeLibrary.self) private var library
    @State private var used: Int64 = 0
    @State private var export: ExportRequest?

    var body: some View {
        let all = originals
        Section {
            LabeledContent("Videos", value: "\(all.count) \u{00B7} \(used.formatted(.byteCount(style: .file)))")
            if let free = TapeLibrary.freeSpace {
                LabeledContent("Free on this iPhone", value: free.formatted(.byteCount(style: .file)))
            }
            if library.unreadable > 0 {
                LabeledContent("Unfinished files kept", value: "\(library.unreadable)")
            }
            if !all.isEmpty {
                Button("Save or Share All Originals\u{2026}") { export = .scenes(all) }
            }
        } header: {
            Text("Your videos")
        } footer: {
            Text("Videos are kept on this iPhone only, which isn't a backup. Save the originals to Photos or somewhere else to have a second copy. They don't record where you were.")
        }
        .task { used = await Task.detached { TapeLibrary.usedSpace() }.value }
        .sheet(item: $export) { ExportSheet(request: $0) }
    }

    /// Every video once, including those only a tape still holds.
    private var originals: [Clip] {
        var seen = Set<UUID>()
        return (library.clips + library.tapes.flatMap(\.clips).map { c in
            var whole = c
            whole.trimStart = nil
            whole.trimEnd = nil
            return whole
        }).filter { seen.insert($0.sourceID).inserted }
    }
}
