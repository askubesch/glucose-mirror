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

    /// Called when older readings were filled in, so the watch can redraw.
    var onFilled: (() -> Void)?

    /// The stretch that holds every gap in the last `hours`, or nil if complete.
    func gap(hours: Double) -> (from: Date, to: Date)? {
        let end = Date(), start = end.addingTimeInterval(-hours * 3600)
        let marks = [start] + readings.map(\.date).filter { $0 > start && $0 < end } + [end]
        var from: Date?, to: Date?
        for (a, b) in zip(marks, marks.dropFirst()) where b.timeIntervalSince(a) > 450 {
            if from == nil { from = a }
            to = b
        }
        guard let f = from, let t = to else { return nil }
        return (f, t)
    }

    /// Put missing readings in their place. Ones we already have are kept as is.
    /// With `check`, the extra readings must agree with ours where they overlap,
    /// so data from someone else's site can never be mixed in.
    @discardableResult
    func fill(_ extra: [GlucoseReading], check: Bool) -> Int {
        if check {
            var seen = 0, agree = 0
            for r in readings {
                guard let e = extra.min(by: { abs($0.date.timeIntervalSince(r.date)) < abs($1.date.timeIntervalSince(r.date)) }),
                      abs(e.date.timeIntervalSince(r.date)) < 150 else { continue }
                seen += 1
                if abs(e.value - r.value) <= 20 { agree += 1 }
            }
            guard seen >= 2, Double(agree) >= Double(seen) * 0.8 else { return 0 }
        }
        let oldest = Date().addingTimeInterval(-60 * 60 * 25), newest = Date().addingTimeInterval(60)
        var all = readings
        for e in extra where e.date > oldest && e.date < newest {
            if !all.contains(where: { abs($0.date.timeIntervalSince(e.date)) < 150 }) { all.append(e) }
        }
        let added = all.count - readings.count
        guard added > 0 else { return 0 }
        let before = readings.last?.date ?? .distantPast
        readings = all.sorted { $0.date < $1.date }
        pushShare()
        if let last = readings.last, last.date > before { onNewReading?(last) } else { onFilled?() }
        return added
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
