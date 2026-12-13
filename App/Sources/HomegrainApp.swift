import SwiftUI

@main
struct HomegrainApp: App {
    @State private var settings = AppSettings()
    @State private var light = MotionLight()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(light)
        }
    }
}
