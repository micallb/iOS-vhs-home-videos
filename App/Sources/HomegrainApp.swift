import SwiftUI
import UIKit

@main
struct HomegrainApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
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

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ScreenTurn.allowed
    }
}

/// While a take runs the screen stays the way it was turned when it started, so the
/// picture on it and the picture in the file agree. (An iPad window, or a fold, can still
/// change shape; the file keeps going regardless.)
enum ScreenTurn {
    private static var held: UIInterfaceOrientationMask?

    static var allowed: UIInterfaceOrientationMask {
        held ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
    }

    static func hold(_ on: Bool) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if on, let o = scenes.first?.effectiveGeometry.interfaceOrientation, o != .unknown {
            held = UIInterfaceOrientationMask(rawValue: 1 << UInt(o.rawValue))
        } else {
            held = nil
        }
        for s in scenes {
            for w in s.windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        }
    }
}
