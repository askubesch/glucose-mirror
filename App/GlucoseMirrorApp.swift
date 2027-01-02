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
                .onChange(of: settings.darkMode) { on in
                    GlucoseShare.setDark(on)
                    WidgetCenter.shared.reloadAllTimelines()
                }
                .onAppear {
                    GlucoseShare.setDark(settings.darkMode)
                    controller.configure(from: settings)
                    AlertEngine.shared.requestAuthorization()
                    WatchLink.shared.activate()
                    WatchLink.shared.setThresholds(low: settings.low, high: settings.high,
                                                   urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh)
                    WatchLink.shared.setSensor(settings.displaySensor.rawValue)
                    WatchLink.shared.setGraphHeight(settings.watchGraphHeight)
                    WatchLink.shared.setDefaultView(settings.watchDefaultHours)
                    store.configureShare(low: settings.low, high: settings.high,
                                         urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh,
                                         label: settings.displaySensor.rawValue)
                    store.onFilled = { [weak store] in WatchLink.shared.send(store?.readings ?? []) }
                    store.onNewReading = { [weak store, weak controller] reading in
                        controller?.fillGaps(from: settings)
                        WatchLink.shared.send(store?.readings ?? [])
                        AlertEngine.shared.evaluate(value: reading.value, at: reading.date, settings: settings)
                        AlertEngine.shared.armNoData(after: reading.date, settings: settings)
                        LiveActivityController.shared.push(value: reading.value, trendRaw: reading.trend.rawValue,
                                                           date: reading.date, low: settings.low, high: settings.high,
                                                           enabled: settings.liveActivityOn)
                    }
                    if settings.liveActivityOn, let r = store.latest {
                        LiveActivityController.shared.push(value: r.value, trendRaw: r.trend.rawValue, date: r.date,
                                                           low: settings.low, high: settings.high, enabled: true)
                    }
                }
                .onChange(of: settings.liveActivityOn) { on in
                    if on, let r = store.latest {
                        LiveActivityController.shared.push(value: r.value, trendRaw: r.trend.rawValue, date: r.date,
                                                           low: settings.low, high: settings.high, enabled: true)
                    } else if !on {
                        LiveActivityController.shared.endNow()
                    }
                }
                .onChange(of: settings.watchGraphHeight) { _ in WatchLink.shared.setGraphHeight(settings.watchGraphHeight) }
                .onChange(of: settings.watchDefaultHours) { _ in WatchLink.shared.setDefaultView(settings.watchDefaultHours) }
                .modifier(NoDataWatcher(settings: settings, store: store))
                .onChange(of: settings.inputSourceRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
                .onChange(of: settings.nightscoutSensorRaw) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
                .onChange(of: settings.transmitterID) { _ in WatchLink.shared.setSensor(settings.displaySensor.rawValue); saveShareAndReloadWidget() }
                .onChange(of: settings.low) { _ in pushThresholds() }
                .onChange(of: settings.high) { _ in pushThresholds() }
                .onChange(of: settings.urgentLow) { _ in pushThresholds() }
                .onChange(of: settings.urgentHigh) { _ in pushThresholds() }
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
        store.configureShare(low: settings.low, high: settings.high,
                             urgentLow: settings.urgentLow, urgentHigh: settings.urgentHigh,
                             label: settings.displaySensor.rawValue)
    }
}

/// Re-sets the "no readings" alert when its settings or the source change.
struct NoDataWatcher: ViewModifier {
    @ObservedObject var settings: AppSettings
    let store: GlucoseStore
    func body(content: Content) -> some View {
        content
            .onChange(of: settings.noDataOn) { _ in arm() }
            .onChange(of: settings.noDataMinutes) { _ in arm() }
            .onChange(of: settings.alertsEnabled) { _ in arm() }
            .onChange(of: settings.inputSourceRaw) { _ in arm() }
    }
    private func arm() { AlertEngine.shared.armNoData(after: store.latest?.date, settings: settings) }
}

/// Banner shown across the top while an alert is active, with OK to dismiss it.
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
                Text("OK").bold()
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
