import Foundation

/// Pulls readings from Dexcom Share, the same service the Dexcom app uses for
/// followers. Needs a Dexcom account with Share turned on. This is an internet
/// source, an alternative to Nightscout for when nothing is paired over
/// Bluetooth. It logs in for a session, then polls the latest values.
final class DexcomShareSource: NSObject, FetchingSource {

    let displayName = "Dexcom Share"
    var onStatus: ((String) -> Void)?

    private let username: String
    private let password: String
    private let base: String
    private let appId = "d89443d2-327c-4a6f-89e5-496bbb0317db"   // Share app id

    private weak var store: GlucoseStore?
    private var sessionId: String?
    private var timer: Timer?

    init(username: String, password: String, outsideUS: Bool) {
        self.username = username
        self.password = password
        self.base = outsideUS
            ? "https://shareous1.dexcom.com/ShareWebServices/Services"
            : "https://share2.dexcom.com/ShareWebServices/Services"
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.poll() }
    }

    func refresh() { poll() }

    /// Fetch the last 24 hours once, for filling gaps, without becoming the source.
    func fetchOnce(_ done: @escaping ([GlucoseReading]) -> Void) { onHistory = done; poll() }
    private var onHistory: (([GlucoseReading]) -> Void)?

    func stop() { timer?.invalidate(); timer = nil }

    private func status(_ s: String) { DispatchQueue.main.async { self.onStatus?(s) } }

    private func request(_ path: String, query: String? = nil, json: [String: Any]?,
                         done: @escaping (Data?) -> Void) {
        var urlStr = base + "/" + path
        if let q = query { urlStr += "?" + q }
        guard let url = URL(string: urlStr) else { done(nil); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Dexcom Share/3.0.2.11 CFNetwork/672.0.2 Darwin/14.0.0",
                     forHTTPHeaderField: "User-Agent")
        if let json = json { req.httpBody = try? JSONSerialization.data(withJSONObject: json) }
        else { req.httpBody = Data() }
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            done(code == 200 ? data : nil)
        }.resume()
    }

    private func quoted(_ data: Data?) -> String? {
        guard let data = data, var s = String(data: data, encoding: .utf8) else { return nil }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"\n\r "))
        return s.isEmpty || s.contains(" ") ? nil : s
    }

    private func login(_ done: @escaping (String?) -> Void) {
        status("Signing in to Dexcom Share…")
        request("General/AuthenticatePublisherAccount",
                json: ["accountName": username, "password": password, "applicationId": appId]) { [weak self] d in
            guard let self = self, let accountId = self.quoted(d) else {
                self?.status("Dexcom Share sign-in failed. Check your login.")
                done(nil); return
            }
            self.request("General/LoginPublisherAccountById",
                         json: ["accountId": accountId, "password": self.password, "applicationId": self.appId]) { d2 in
                let sid = self.quoted(d2)
                if sid == nil { self.status("Dexcom Share sign-in failed. Check your login.") }
                done(sid)
            }
        }
    }

    private func poll() {
        if let sid = sessionId {
            read(sid) { [weak self] ok in
                if !ok { self?.sessionId = nil; self?.loginThenRead() }
            }
        } else {
            loginThenRead()
        }
    }

    private func loginThenRead() {
        login { [weak self] sid in
            guard let self = self, let sid = sid else { return }
            self.sessionId = sid
            self.read(sid) { _ in }
        }
    }

    private func read(_ sid: String, done: @escaping (Bool) -> Void) {
        let q = "sessionId=\(sid)&minutes=1440&maxCount=288"
        request("Publisher/ReadPublisherLatestGlucoseValues", query: q, json: nil) { [weak self] data in
            guard let self = self,
                  let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                done(false); return
            }
            let readings: [GlucoseReading] = arr.compactMap { e in
                guard let v = e["Value"] as? Int else { return nil }
                let date = Self.parseWT(e["WT"] as? String) ?? Date()
                return GlucoseReading(value: v, date: date, trend: Self.trend(e["Trend"]))
            }
            guard !readings.isEmpty else { done(false); return }
            DispatchQueue.main.async {
                if let history = self.onHistory { history(readings); return }
                self.store?.replaceAll(readings)
                self.status("Connected to Dexcom Share")
            }
            done(true)
        }
    }

    /// "/Date(1700000000000+0000)/" -> Date. Pulls the first long run of digits.
    static func parseWT(_ s: String?) -> Date? {
        guard let s = s else { return nil }
        var digits = ""
        for ch in s { if ch.isNumber { digits.append(ch) } else if !digits.isEmpty { break } }
        guard let ms = Double(digits), ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000.0)
    }

    /// Share trend is a number (1=DoubleUp…7=DoubleDown) on older accounts or a
    /// string on newer ones. Handle both.
    static func trend(_ any: Any?) -> TrendDirection {
        if let n = any as? Int {
            switch n {
            case 1: return .doubleUp
            case 2: return .singleUp
            case 3: return .fortyFiveUp
            case 4: return .flat
            case 5: return .fortyFiveDown
            case 6: return .singleDown
            case 7: return .doubleDown
            default: return .none
            }
        }
        if let s = any as? String {
            switch s {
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
        return .none
    }
}
