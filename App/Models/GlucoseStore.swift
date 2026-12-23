import SwiftUI
import Combine

/// Holds the stream of readings and publishes the latest value and its age.
final class GlucoseStore: ObservableObject {
    @Published private(set) var readings: [GlucoseReading] = []
    @Published private(set) var now: Date = Date()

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

    func add(_ reading: GlucoseReading) {
        readings.append(reading)
        // Keep 24h of 5-min samples plus headroom.
        let cutoff = Date().addingTimeInterval(-60 * 60 * 25)
        readings.removeAll { $0.date < cutoff }
    }

    func replaceAll(_ new: [GlucoseReading]) {
        readings = new.sorted { $0.date < $1.date }
    }

    func readings(within hours: Double) -> [GlucoseReading] {
        let cutoff = now.addingTimeInterval(-hours * 3600)
        return readings.filter { $0.date >= cutoff }
    }
}
