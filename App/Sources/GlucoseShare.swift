import Foundation

/// Shared storage for the latest reading, in an App Group both the watch app
/// and the complication can read. The complication runs in its own process, so
/// this is how it sees the current glucose.
enum GlucoseShare {
    static let suiteName = "group.com.kubesch.glucosemirror"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: suiteName) }

    static func save(value: Int, trend: TrendDirection, date: Date) {
        guard let d = defaults else { return }
        d.set(value, forKey: "value")
        d.set(trend.rawValue, forKey: "trend")
        d.set(date.timeIntervalSince1970, forKey: "date")
    }

    static func load() -> (value: Int, trend: TrendDirection, date: Date)? {
        guard let d = defaults, d.object(forKey: "value") != nil else { return nil }
        let v = d.integer(forKey: "value")
        let t = TrendDirection(rawValue: d.string(forKey: "trend") ?? "none") ?? .none
        let date = Date(timeIntervalSince1970: d.double(forKey: "date"))
        return (v, t, date)
    }
}
