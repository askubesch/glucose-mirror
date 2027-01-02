import Foundation

/// Pulls real readings from a Nightscout site over the internet. Great for
/// living with the app before switching to direct sensor reading. Needs wifi
/// or cellular; shows the last reading as stale when offline.
final class NightscoutSource: FetchingSource {
    let displayName = "Nightscout"

    private let base: String
    private let token: String
    private weak var store: GlucoseStore?
    private var timer: Timer?
    var onStatus: ((String) -> Void)?

    init(base: String, token: String) {
        // Normalize: strip trailing slash.
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.hasSuffix("/") { b.removeLast() }
        self.base = b
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func start(into store: GlucoseStore) {
        self.store = store
        onStatus?("Connecting…")
        fetch()
        // Nightscout updates every 5 minutes; poll every 60s to stay current.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.fetch()
        }
    }

    func refresh() { fetch() }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func url() -> URL? {
        var s = "\(base)/api/v1/entries/sgv.json?count=288"
        if !token.isEmpty { s += "&token=\(token)" }
        return URL(string: s)
    }

    private func fetch() {
        guard let u = url() else { return }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self else { return }
            guard let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else {
                DispatchQueue.main.async { self.onStatus?("Couldn't reach Nightscout. Check the URL.") }
                return
            }
            var readings: [GlucoseReading] = arr.compactMap { e in
                guard let sgv = e["sgv"] as? Int,
                      let ms = (e["date"] as? Double) ?? (e["date"] as? Int).map(Double.init)
                else { return nil }
                let dir = (e["direction"] as? String) ?? "NONE"
                return GlucoseReading(value: sgv,
                                      date: Date(timeIntervalSince1970: ms / 1000.0),
                                      trend: Self.trend(dir))
            }
            readings.sort { $0.date > $1.date }   // newest first
            // If Nightscout didn't send a usable direction, derive the latest
            // arrow from the rate of change over the last ~15 minutes, the way
            // Dexcom smooths it, instead of one jumpy 5-minute step.
            if readings.count >= 2, readings[0].trend == .none {
                let t = Self.smoothedTrend(readings: readings)
                readings[0] = GlucoseReading(value: readings[0].value,
                                             date: readings[0].date, trend: t)
            }
            guard !readings.isEmpty else {
                DispatchQueue.main.async { self.onStatus?("Connected, but no readings came back.") }
                return
            }
            DispatchQueue.main.async {
                self.store?.replaceAll(readings)
                self.onStatus?("Connected to Nightscout")
            }
        }.resume()
    }

    /// One-off fetch of up to `count` recent readings, for the Stats view.
    static func fetchHistory(base: String, token: String, count: Int,
                             since: Date? = nil,
                             completion: @escaping ([GlucoseReading]) -> Void) {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.hasSuffix("/") { b.removeLast() }
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = "\(b)/api/v1/entries/sgv.json?count=\(count)"
        // Bound by date so the server returns the whole span, not just its default page.
        if let since = since {
            let ms = Int(since.timeIntervalSince1970 * 1000)
            s += "&find[date][$gte]=\(ms)"
        }
        if !t.isEmpty { s += "&token=\(t)" }
        guard let u = URL(string: s) else { completion([]); return }
        var req = URLRequest(url: u)
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else { DispatchQueue.main.async { completion([]) }; return }
            let readings: [GlucoseReading] = arr.compactMap { e in
                guard let sgv = e["sgv"] as? Int,
                      let ms = (e["date"] as? Double) ?? (e["date"] as? Int).map(Double.init)
                else { return nil }
                return GlucoseReading(value: sgv,
                                      date: Date(timeIntervalSince1970: ms / 1000.0),
                                      trend: trend((e["direction"] as? String) ?? "NONE"))
            }
            DispatchQueue.main.async { completion(readings) }
        }.resume()
    }

    static func trend(_ dir: String) -> TrendDirection {
        switch dir {
        case "DoubleUp": return .doubleUp
        case "SingleUp": return .singleUp
        case "FortyFiveUp": return .fortyFiveUp
        case "Flat": return .flat
        case "FortyFiveDown": return .fortyFiveDown
        case "SingleDown": return .singleDown
        case "DoubleDown": return .doubleDown
        default: return .none
        }
    }

    /// Dexcom-style arrow from the rate of change over the last ~15 minutes.
    /// `readings` must be newest-first. Picks the reading nearest 15 min before
    /// the latest (falling back to the oldest available within that window) so a
    /// single noisy step doesn't swing the arrow, matching the Dexcom app.
    static func smoothedTrend(readings: [GlucoseReading]) -> TrendDirection {
        guard let latest = readings.first else { return .flat }
        let target = latest.date.addingTimeInterval(-15 * 60)
        // Among readings older than the latest, take the one closest to 15 min back.
        let older = readings.dropFirst().filter { $0.date < latest.date }
        guard let ref = older.min(by: {
            abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
        }) else { return .flat }
        return computedTrend(latest: latest, previous: ref)
    }

    /// Dexcom-style arrow from the rate of change (mg/dL per minute) between two
    /// readings.
    static func computedTrend(latest: GlucoseReading, previous: GlucoseReading) -> TrendDirection {
        let mins = latest.date.timeIntervalSince(previous.date) / 60.0
        guard mins > 0.5 else { return .flat }
        let rate = Double(latest.value - previous.value) / mins
        switch rate {
        case 3...:        return .doubleUp
        case 2..<3:       return .singleUp
        case 1..<2:       return .fortyFiveUp
        case -1...1:      return .flat
        case -2 ..< -1:   return .fortyFiveDown
        case -3 ..< -2:   return .singleDown
        default:          return .doubleDown
        }
    }
}
