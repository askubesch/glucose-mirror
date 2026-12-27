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
                    WatchLink.shared.onSensor = { [settings] label in
                        settings.sensorLabel = label
                    }
                    WatchLink.shared.onGraphHeight = { [settings] h in
                        settings.watchGraphHeight = h
                    }
                    WatchLink.shared.onDefaultView = { [settings] dv in
                        settings.watchDefaultHours = dv
                    }
                    WatchLink.shared.onThresholds = { [settings] low, high, ul, uh in
                        settings.low = low; settings.high = high
                        settings.urgentLow = ul; settings.urgentHigh = uh
                        GlucoseShare.save(readings: store.readings,
                                          low: low, high: high, urgentLow: ul, urgentHigh: uh)
                        WidgetCenter.shared.reloadAllTimelines()
                    }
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
