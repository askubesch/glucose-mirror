import SwiftUI

@main
struct GlucoseMirrorWatchApp: App {
    @StateObject private var store = GlucoseStore()
    @StateObject private var settings = AppSettings()
    @State private var source = SimulatedSource()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(settings)
                .onAppear { source.start(into: store) }
        }
    }
}
