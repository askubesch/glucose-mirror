import SwiftUI

@main
struct GlucoseMirrorWatchApp: App {
    @StateObject private var store = GlucoseStore()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(settings)
        }
    }
}
