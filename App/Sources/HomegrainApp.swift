import SwiftUI

@main
struct HomegrainApp: App {
    @State private var settings = AppSettings()
    @State private var light = MotionLight()
    @State private var library: TapeLibrary
    @State private var camcorder: Camcorder

    init() {
        let library = TapeLibrary()
        _library = State(initialValue: library)
        _camcorder = State(initialValue: Camcorder(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(light)
                .environment(camcorder)
                .environment(library)
        }
    }
}
