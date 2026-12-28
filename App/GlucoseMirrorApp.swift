import SwiftUI
import WidgetKit

@main
struct GlucoseMirrorApp: App {
    @StateObject private var store: GlucoseStore
    @StateObject private var controller: CGMController
    @StateObject private var settings = AppSettings()
    @ObservedObject private var engine = AlertEngine.shared

    init() {
        let s = GlucoseStore()
        _store = StateObject(wrappedValue: s)
        _controller = StateObject(wrappedValue: CGMController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                HomeView()
                    .environmentObject(store)
                    .environmentObject(controller)
                    .environmentObject(settings)
                if let alarm = engine.active {
                    AlarmBanner(alarm: alarm) { engine.silence() }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
                .animation(.easeOut(duration: 0.2), value: engine.active)
                .preferredColorScheme(settings.darkMode ? .dark : .light)
                .onAppear {
                    controller.configure(from: settings)
                    AlertEngine.shared.requestAuthorization()
                    WatchLink.shared.activate()
                    WatchLink.shared.setThresholds(low: settings.low, high: settings.high,
                                                   urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
                    WatchLink.shared.setSensor(settings.displaySensor.rawValue)
                    WatchLink.shared.setGraphHeight(settings.watchGraphHeight)
                    WatchLink.shared.setDefaultView(settings.watchDefaultHours)
                }
                .onChange(of: settings.watchGraphHeight) { _ in WatchLink.shared.setGraphHeight(settings.watchGraphHeight) }
                .onChange(of: settings.watchDefaultHours) { _ in WatchLink.shared.setDefaultView(settings.watchDefaultHours) }
                .onChange(of: store.readings) { _ in
                    WatchLink.shared.send(store.readings)
                    saveShareAndReloadWidget()
                    if let r = store.latest { AlertEngine.shared.evaluate(value: r.value, at: r.date, settings: settings) }
                }
                .onChange(of: settings.sensorTypeRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
                .onChange(of: settings.nightscoutSensorRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
                .onChange(of: settings.transmitterID) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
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
                .onChange(of: settings.libreEmail) { _ in controller.configure(from: settings) }
                .onChange(of: settings.librePassword) { _ in controller.configure(from: settings) }
                .onChange(of: settings.libreOutsideUS) { _ in controller.configure(from: settings) }
                .onChange(of: settings.librePullOn) { _ in controller.configure(from: settings) }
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
        GlucoseShare.setSensorLabel(settings.displaySensor.rawValue)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Red banner shown across the top when an alarm is sounding, with a Silence button.
struct AlarmBanner: View {
    let alarm: AlertEngine.ActiveAlarm
    let onSilence: () -> Void

    private var isLow: Bool { alarm.title.contains("Low") }
    private var color: Color {
        isLow ? Color(red: 0.90, green: 0.20, blue: 0.20) : Color(red: 0.95, green: 0.72, blue: 0.10)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(alarm.title).font(.headline)
                Text("\(alarm.value) mg/dL").font(.subheadline).opacity(0.9)
            }
            Spacer()
            Button(action: onSilence) {
                Text("Silence").bold()
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color.white.opacity(0.25))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .padding(.top, 50)
        .frame(maxWidth: .infinity)
        .background(color.ignoresSafeArea(edges: .top))
    }
}
