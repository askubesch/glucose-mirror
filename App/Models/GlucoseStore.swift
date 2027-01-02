import SwiftUI
import Combine
import WidgetKit

/// Holds the stream of readings and publishes the latest value and its age.
final class GlucoseStore: ObservableObject {
    @Published private(set) var readings: [GlucoseReading] = []
    @Published private(set) var now: Date = Date()

    /// Called on every reading (foreground or background) so alerts and the
    /// watch update from the data layer, not from a screen that may be closed.
    var onNewReading: ((GlucoseReading) -> Void)?

    /// A publisher for readings changes, usable from other objects.
    var readingsPublisher: AnyPublisher<[GlucoseReading], Never> { $readings.eraseToAnyPublisher() }

    private var ticker: AnyCancellable?

    init() {
        // Drive the "minutes ago" label and staleness once a second.
        ticker = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] t in self?.now = t }
    }

    var latest: GlucoseReading? { readings.last }

    /// Seconds since the most recent reading.
    var ageSeconds: TimeInterval? {
        guard let latest = latest else { return nil }
        return max(0, now.timeIntervalSince(latest.date))
    }

    /// A reading is considered stale once it passes well beyond the 5-minute cadence.
    var isStale: Bool {
        guard let age = ageSeconds else { return true }
        return age > 60 * 11
    }

    /// Human label: "now", "1 min ago", "12 min ago".
    var ageLabel: String {
        guard let age = ageSeconds else { return "no reading" }
        let minutes = Int(age / 60)
        if minutes < 1 { return "now" }
        if minutes == 1 { return "1 min ago" }
        return "\(minutes) min ago"
    }

    // Cached so the data layer can refresh the widget on every reading, even in
    // the background, where SwiftUI view modifiers do not run.
    private var sLow = 70, sHigh = 180, sUrgentLow = 55, sUrgentHigh = 230
    private var sLabel = "G6"

    /// Update the values mirrored to the widget and push them right away.
    func configureShare(low: Int, high: Int, urgentLow: Int, urgentHigh: Int, label: String) {
        sLow = low; sHigh = high; sUrgentLow = urgentLow; sUrgentHigh = urgentHigh; sLabel = label
        pushShare()
    }

    /// Write the latest readings into the App Group and reload the Home Screen
    /// widget. Runs on every new reading so the widget tracks in near real time.
    private func pushShare() {
        GlucoseShare.save(readings: readings, low: sLow, high: sHigh,
                          urgentLow: sUrgentLow, urgentHigh: sUrgentHigh)
        GlucoseShare.setSensorLabel(sLabel)
        DispatchQueue.main.async { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// After a restart, a direct sensor only sends new readings. Put back the
    /// saved ones so the graph isn't empty. Doesn't count as a new reading.
    func restoreSaved() {
        guard readings.isEmpty else { return }
        let cutoff = Date().addingTimeInterval(-60 * 60 * 25)
        readings = GlucoseShare.loadReadings().filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
    }

    func add(_ reading: GlucoseReading) {
        readings.append(reading)
        // Keep 24h of 5-min samples plus headroom.
        let cutoff = Date().addingTimeInterval(-60 * 60 * 25)
        readings.removeAll { $0.date < cutoff }
        pushShare()
        if let last = readings.last { onNewReading?(last) }
    }

    func replaceAll(_ new: [GlucoseReading]) {
        readings = new.sorted { $0.date < $1.date }
        pushShare()
        if let last = readings.last { onNewReading?(last) }
    }

    func readings(within hours: Double) -> [GlucoseReading] {
        let cutoff = now.addingTimeInterval(-hours * 3600)
        return readings.filter { $0.date >= cutoff }
    }
}
