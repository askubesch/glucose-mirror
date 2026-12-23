import SwiftUI
import WidgetKit

@main
struct GlucoseMirrorWatchApp: App {
    @StateObject private var store = GlucoseStore()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(settings)
                .onAppear {
                    WatchLink.shared.onReadings = { [store, settings] readings in
                        store.replaceAll(readings)
                        GlucoseShare.save(readings: readings,
                                          low: settings.low, high: settings.high,
                                          urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    WatchLink.shared.activate()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        WatchLink.shared.requestLatest()
                    }
                }
        }
    }
}
