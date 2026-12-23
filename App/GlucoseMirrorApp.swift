import SwiftUI
import WidgetKit

@main
struct GlucoseMirrorApp: App {
    @StateObject private var store: GlucoseStore
    @StateObject private var controller: CGMController
    @StateObject private var settings = AppSettings()

    init() {
        let s = GlucoseStore()
        _store = StateObject(wrappedValue: s)
        _controller = StateObject(wrappedValue: CGMController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(controller)
                .environmentObject(settings)
                .preferredColorScheme(settings.darkMode ? .dark : .light)
                .onAppear {
                    controller.configure(from: settings)
                    AlertEngine.shared.requestAuthorization()
                    WatchLink.shared.activate()
                    WatchLink.shared.setThresholds(low: settings.low, high: settings.high,
                                                   urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
                    WatchLink.shared.setSensor(settings.displaySensor.rawValue)
                }
                .onChange(of: store.readings) { _ in
                    WatchLink.shared.send(store.readings)
                    saveShareAndReloadWidget()
                    if let r = store.latest { AlertEngine.shared.evaluate(value: r.value, at: r.date, settings: settings) }
                }
                .onChange(of: settings.sensorTypeRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue) }
                .onChange(of: settings.nightscoutSensorRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue) }
                .onChange(of: settings.transmitterID) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue) }
                .onChange(of: settings.low) { _ in pushThresholds() }
                .onChange(of: settings.high) { _ in pushThresholds() }
                .onChange(of: settings.urgentLow) { _ in pushThresholds() }
                .onChange(of: settings.urgentHigh) { _ in pushThresholds() }
                .onChange(of: settings.transmitterID) { _ in controller.configure(from: settings) }
                .onChange(of: settings.sensorTypeRaw) { _ in controller.configure(from: settings) }
                .onChange(of: settings.nightscoutURL) { _ in controller.configure(from: settings) }
                .onChange(of: settings.shareUsername) { _ in controller.configure(from: settings) }
                .onChange(of: settings.sharePassword) { _ in controller.configure(from: settings) }
                .onChange(of: settings.shareUploadOn) { _ in controller.configure(from: settings) }
                .onChange(of: settings.sharePullOn) { _ in controller.configure(from: settings) }
        }
    }

    private func pushThresholds() {
        WatchLink.shared.setThresholds(low: settings.low, high: settings.high,
                                       urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
        saveShareAndReloadWidget()
    }

    /// Mirror the latest readings and thresholds into the App Group and refresh
    /// the Home Screen widget.
    private func saveShareAndReloadWidget() {
        GlucoseShare.save(readings: store.readings,
                          low: settings.low, high: settings.high,
                          urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
