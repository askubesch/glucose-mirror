import Foundation
import CryptoKit

/// Pulls readings from LibreLinkUp, the follower service Abbott's FreeStyle
/// Libre app uploads to. Your Libre 3 app reads the sensor over NFC and
/// Bluetooth and uploads to LibreView; this signs in as a follower and polls
/// your latest values every minute. An internet source, like Nightscout or
/// Dexcom Share, used when nothing is paired over Bluetooth.
final class LibreLinkUpSource: NSObject, FetchingSource {

    let displayName = "FreeStyle Libre"
    var onStatus: ((String) -> Void)?

    private let email: String
    private let password: String
    private var base: String                 // regional host; login may redirect us
    private let product = "llu.ios"
    private let version = "4.12.0"

    private weak var store: GlucoseStore?
    private var token: String?
    private var accountIdHash: String?       // SHA-256 of the user id, required header
    private var patientId: String?
    private var timer: Timer?

    init(email: String, password: String, outsideUS: Bool) {
        self.email = email
        self.password = password
        self.base = outsideUS ? "https://api-eu.libreview.io" : "https://api-us.libreview.io"
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func status(_ s: String) { DispatchQueue.main.async { self.onStatus?(s) } }

    // MARK: - Request plumbing

    private func headers(_ req: inout URLRequest) {
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(product, forHTTPHeaderField: "product")
        req.setValue(version, forHTTPHeaderField: "version")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "cache-control")
        if let t = token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let a = accountIdHash { req.setValue(a, forHTTPHeaderField: "Account-Id") }
    }

    private func parse(_ data: Data?) -> [String: Any]? {
        guard let data = data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func postJSON(_ path: String, body: [String: Any], done: @escaping ([String: Any]?) -> Void) {
        guard let url = URL(string: base + path) else { done(nil); return }
        var req = URLRequest(url: url); req.httpMethod = "POST"; headers(&req)
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, _, _ in done(self.parse(data)) }.resume()
    }

    private func getJSON(_ path: String, done: @escaping ([String: Any]?) -> Void) {
        guard let url = URL(string: base + path) else { done(nil); return }
        var req = URLRequest(url: url); req.httpMethod = "GET"; headers(&req)
        URLSession.shared.dataTask(with: req) { data, _, _ in done(self.parse(data)) }.resume()
    }

    private func sha256Hex(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Flow

    func refresh() { poll() }

    private func poll() {
        if token != nil && patientId != nil {
            readGraph { [weak self] ok in if !ok { self?.resetAndStart() } }
        } else {
            resetAndStart()
        }
    }

    private func resetAndStart() {
        token = nil; patientId = nil; accountIdHash = nil
        login { [weak self] ok in
            guard let self = self, ok else { return }
            self.fetchPatient { ok2 in if ok2 { self.readGraph { _ in } } }
        }
    }

    private func login(_ done: @escaping (Bool) -> Void) {
        status("Signing in to LibreLinkUp…")
        postJSON("/llu/auth/login", body: ["email": email, "password": password]) { [weak self] obj in
            guard let self = self else { done(false); return }
            guard let data = obj?["data"] as? [String: Any] else {
                self.status("LibreLinkUp sign-in failed. Check your email and password.")
                done(false); return
            }
            // First login often redirects to the account's regional host.
            if (data["redirect"] as? Bool) == true, let region = data["region"] as? String {
                self.base = "https://api-\(region).libreview.io"
                self.login(done)
                return
            }
            guard let ticket = data["authTicket"] as? [String: Any],
                  let t = ticket["token"] as? String, !t.isEmpty else {
                self.status("LibreLinkUp needs attention. Open the LibreLinkUp app, accept any pending terms, then try again.")
                done(false); return
            }
            self.token = t
            if let user = data["user"] as? [String: Any], let id = user["id"] as? String {
                self.accountIdHash = self.sha256Hex(id)
            }
            done(true)
        }
    }

    private func fetchPatient(_ done: @escaping (Bool) -> Void) {
        getJSON("/llu/connections") { [weak self] obj in
            guard let self = self else { done(false); return }
            guard let arr = obj?["data"] as? [[String: Any]], let first = arr.first,
                  let pid = first["patientId"] as? String else {
                self.status("No LibreLinkUp connection yet. In LibreLinkUp, follow your own sensor, then try again.")
                done(false); return
            }
            self.patientId = pid
            done(true)
        }
    }

    private func readGraph(_ done: @escaping (Bool) -> Void) {
        guard let pid = patientId else { done(false); return }
        getJSON("/llu/connections/\(pid)/graph") { [weak self] obj in
            guard let self = self, let data = obj?["data"] as? [String: Any] else { done(false); return }
            var readings: [GlucoseReading] = []
            if let graph = data["graphData"] as? [[String: Any]] {
                readings = graph.compactMap { Self.reading(from: $0) }
            }
            // The live measurement carries the trend arrow; the history usually doesn't.
            if let conn = data["connection"] as? [String: Any],
               let gm = conn["glucoseMeasurement"] as? [String: Any],
               let latest = Self.reading(from: gm) {
                readings.removeAll { abs($0.date.timeIntervalSince(latest.date)) < 60 }
                readings.append(latest)
            }
            guard !readings.isEmpty else { done(false); return }
            let sorted = readings.sorted { $0.date < $1.date }
            DispatchQueue.main.async {
                self.store?.replaceAll(sorted)
                self.status("Connected to FreeStyle Libre")
            }
            done(true)
        }
    }

    // MARK: - Parsing

    private static let utcFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "M/d/yyyy h:mm:ss a"; return f
    }()
    private static let localFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d/yyyy h:mm:ss a"; return f
    }()

    static func reading(from m: [String: Any]) -> GlucoseReading? {
        let value: Int
        if let v = m["ValueInMgPerDl"] as? Int { value = v }
        else if let v = m["ValueInMgPerDl"] as? Double { value = Int(v) }
        else if let v = m["Value"] as? Int { value = v }
        else if let v = m["Value"] as? Double { value = Int(v) }
        else { return nil }
        guard value > 0 else { return nil }

        var date: Date?
        if let ft = m["FactoryTimestamp"] as? String { date = utcFmt.date(from: ft) }
        if date == nil, let ts = m["Timestamp"] as? String { date = localFmt.date(from: ts) }
        guard let d = date else { return nil }

        return GlucoseReading(value: value, date: d, trend: trend(m["TrendArrow"]))
    }

    /// Libre uses five trend levels, no double arrows.
    static func trend(_ any: Any?) -> TrendDirection {
        guard let n = any as? Int else { return .none }
        switch n {
        case 1: return .singleDown
        case 2: return .fortyFiveDown
        case 3: return .flat
        case 4: return .fortyFiveUp
        case 5: return .singleUp
        default: return .none
        }
    }
}
