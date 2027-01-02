import Foundation

/// Shared storage for the watch complications, in an App Group both the watch
/// app and the complication can read. Holds the latest reading plus a short
/// history and the target thresholds, so a complication can draw a mini graph.
enum GlucoseShare {
    static let suiteName = "group.com.kubesch.glucosemirror"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: suiteName) }

    static func save(readings: [GlucoseReading], low: Int, high: Int, urgentLow: Int, urgentHigh: Int) {
        guard let d = defaults else { return }
        // Keep up to 24h of 5-min samples so the widgets can offer 6/12/24h views.
        let recent = Array(readings.suffix(288))
        d.set(recent.map { $0.value }, forKey: "values")
        d.set(recent.map { $0.date.timeIntervalSince1970 }, forKey: "dates")
        d.set(low, forKey: "low")
        d.set(high, forKey: "high")
        d.set(urgentLow, forKey: "urgentLow")
        d.set(urgentHigh, forKey: "urgentHigh")
        if let last = recent.max(by: { $0.date < $1.date }) {
            d.set(last.value, forKey: "value")
            d.set(last.trend.rawValue, forKey: "trend")
            d.set(last.date.timeIntervalSince1970, forKey: "date")
        }
    }

    static func load() -> (value: Int, trend: TrendDirection, date: Date)? {
        guard let d = defaults, d.object(forKey: "value") != nil else { return nil }
        let v = d.integer(forKey: "value")
        let t = TrendDirection(rawValue: d.string(forKey: "trend") ?? "none") ?? .none
        let date = Date(timeIntervalSince1970: d.double(forKey: "date"))
        return (v, t, date)
    }

    static func loadReadings() -> [GlucoseReading] {
        guard let d = defaults,
              let values = d.array(forKey: "values") as? [Int],
              let dates = d.array(forKey: "dates") as? [Double],
              values.count == dates.count else { return [] }
        return zip(values, dates).map {
            GlucoseReading(value: $0, date: Date(timeIntervalSince1970: $1), trend: .none)
        }
    }

    static func thresholds() -> (low: Int, high: Int, urgentLow: Int, urgentHigh: Int) {
        guard let d = defaults, d.object(forKey: "high") != nil else { return (70, 180, 55, 230) }
        return (d.integer(forKey: "low"), d.integer(forKey: "high"),
                d.integer(forKey: "urgentLow"), d.integer(forKey: "urgentHigh"))
    }

    /// Gluco's own light or dark setting, for widgets that follow it. Dark until known.
    static func setDark(_ on: Bool) { defaults?.set(on, forKey: "appDark") }
    static func isDark() -> Bool { defaults?.object(forKey: "appDark") as? Bool ?? true }

    /// The selected sensor label (G4 / G6 / G7), shown on the widgets.
    static func setSensorLabel(_ s: String) { defaults?.set(s, forKey: "sensorLabel") }
    static func sensorLabel() -> String { defaults?.string(forKey: "sensorLabel") ?? "" }
}
