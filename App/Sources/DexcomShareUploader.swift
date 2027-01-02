import Foundation

/// Where the upload to Dexcom Share stands.
enum ShareUploadState: Equatable {
    case off, signingIn
    case on(lastUpload: Date?)      // a date only once Dexcom has accepted a reading
    case failed(String)
}

/// Pushes readings UP to Dexcom Share so they appear in the Dexcom Follow app.
/// This is the publisher side of Share: sign in to your Dexcom account, make
/// sure a receiver serial is assigned to it, then post each reading. Used while
/// the app is connected directly to a G4, G6, or G7 over Bluetooth.
///
/// First pass of the publisher protocol; confirm by watching the Follow app.
/// Note: running this alongside the official Dexcom app's own Share upload for
/// the same account can conflict, since both act as the publisher.
final class DexcomShareUploader {

    var onState: ((ShareUploadState) -> Void)?

    private let username: String
    private let password: String
    private let base: String
    private let receiverSN: String
    private let appId = "d89443d2-327c-4a6f-89e5-496bbb0317db"

    private var sessionId: String?
    private var assigned = false
    private var lastSentDate: Date?
    private var lastCode = 0        // 0 when the server could not be reached

    init(username: String, password: String, outsideUS: Bool, receiverSN: String) {
        self.username = username
        self.password = password
        self.receiverSN = receiverSN.isEmpty ? "SM00000000" : receiverSN
        self.base = outsideUS
            ? "https://shareous1.dexcom.com/ShareWebServices/Services"
            : "https://share2.dexcom.com/ShareWebServices/Services"
    }

    private func report(_ s: ShareUploadState) { DispatchQueue.main.async { self.onState?(s) } }

    private func post(_ path: String, query: String? = nil, json: Any?, done: @escaping (Data?) -> Void) {
        var urlStr = base + "/" + path
        if let q = query { urlStr += "?" + q }
        guard let url = URL(string: urlStr) else { done(nil); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Dexcom Share/3.0.2.11 CFNetwork/672.0.2 Darwin/14.0.0", forHTTPHeaderField: "User-Agent")
        if let json = json { req.httpBody = try? JSONSerialization.data(withJSONObject: json) }
        else { req.httpBody = Data() }
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            self.lastCode = code
            done((200...299).contains(code) ? (data ?? Data()) : nil)
        }.resume()
    }

    private func quoted(_ data: Data?) -> String? {
        guard let data = data, var s = String(data: data, encoding: .utf8) else { return nil }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"\n\r "))
        // Dexcom can answer a bad login with an id of all zeros.
        if s.isEmpty || s.contains(" ") || s.allSatisfy({ $0 == "0" || $0 == "-" }) { return nil }
        return s
    }

    /// Upload one reading, signing in and assigning the receiver on first use.
    func upload(value: Int, trend: TrendDirection, date: Date) {
        if let last = lastSentDate, date.timeIntervalSince(last) < 60 { return }   // de-dupe
        ensureSession { [weak self] sid in
            guard let self = self, let sid = sid else { return }
            self.postEGV(sid, value: value, trend: trend, date: date) { ok in
                if ok { self.lastSentDate = date; self.report(.on(lastUpload: Date())) }
                else {
                    self.sessionId = nil   // force re-login next time
                    self.report(.failed("The last reading didn't upload. Gluco tries again with the next one."))
                }
            }
        }
    }

    /// Check the login only. Does not touch which receiver the account uploads
    /// from, so a Dexcom app that is uploading now is left alone.
    func check(_ done: @escaping (String?) -> Void) {
        signIn { sid, problem in DispatchQueue.main.async { done(sid == nil ? problem : nil) } }
    }

    private func signIn(_ done: @escaping (String?, String) -> Void) {
        let fail = {
            done(nil, self.lastCode == 0
                 ? "Couldn't reach Dexcom. Check your internet and try again."
                 : "Dexcom didn't accept this login. Check the username, password and Outside the US.")
        }
        post("General/AuthenticatePublisherAccount",
             json: ["accountName": username, "password": password, "applicationId": appId]) { d in
            guard let accountId = self.quoted(d) else { fail(); return }
            self.post("General/LoginPublisherAccountById",
                      json: ["accountId": accountId, "password": self.password, "applicationId": self.appId]) { d2 in
                guard let sid = self.quoted(d2) else { fail(); return }
                done(sid, "")
            }
        }
    }

    private func ensureSession(_ done: @escaping (String?) -> Void) {
        if let sid = sessionId, assigned { done(sid); return }
        signIn { [weak self] sid, problem in
            guard let self = self else { done(nil); return }
            guard let sid = sid else { self.report(.failed(problem)); done(nil); return }
            self.sessionId = sid
            self.assignReceiver(sid) { self.assigned = true; done(sid) }
        }
    }

    /// Make sure the receiver serial is registered to this account.
    private func assignReceiver(_ sid: String, done: @escaping () -> Void) {
        post("Publisher/StartRemoteMonitoringSession",
             query: "sessionId=\(sid)&serialNumber=\(receiverSN)", json: nil) { [weak self] _ in
            guard let self = self else { done(); return }
            self.post("Publisher/ReplacePublisherAccountMonitoredReceiver",
                      query: "sessionId=\(sid)&serialNumber=\(receiverSN)", json: nil) { _ in done() }
        }
    }

    private func postEGV(_ sid: String, value: Int, trend: TrendDirection, date: Date,
                         done: @escaping (Bool) -> Void) {
        let ms = Int(date.timeIntervalSince1970 * 1000)
        let wt = "/Date(\(ms))/"
        let tz = TimeZone.current.secondsFromGMT() / 3600
        let body: [String: Any] = [
            "SN": receiverSN,
            "TA": tz,
            "Egvs": [["Trend": Self.ordinal(trend), "Value": value, "ST": wt, "DT": wt]]
        ]
        post("Publisher/PostReceiverEgvRecords", query: "sessionId=\(sid)", json: body) { data in
            done(data != nil)
        }
    }

    static func ordinal(_ t: TrendDirection) -> Int {
        switch t {
        case .doubleUp: return 1
        case .singleUp: return 2
        case .fortyFiveUp: return 3
        case .flat: return 4
        case .fortyFiveDown: return 5
        case .singleDown: return 6
        case .doubleDown: return 7
        case .none: return 0
        }
    }
}
