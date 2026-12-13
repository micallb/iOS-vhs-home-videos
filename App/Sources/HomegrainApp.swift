import SwiftUI

@main
struct HomegrainApp: App {
    @State private var settings = AppSettings()
    @State private var light = MotionLight()
    @State private var camcorder = Camcorder()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(light)
                .environment(camcorder)
        }
    }
}
