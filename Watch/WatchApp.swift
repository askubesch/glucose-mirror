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
                    WatchLink.shared.onReadings = { [store] readings in
                        store.replaceAll(readings)
                        if let last = readings.max(by: { $0.date < $1.date }) {
                            GlucoseShare.save(value: last.value, trend: last.trend, date: last.date)
                            WidgetCenter.shared.reloadAllTimelines()
                        }
                    }
                    WatchLink.shared.activate()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        WatchLink.shared.requestLatest()
                    }
                }
        }
    }
}
