import Foundation
import WatchConnectivity

/// Keeps the watch's readings in sync with the phone. The phone pushes the
/// latest state via application context (survives the watch waking), and the
/// watch can also ask the phone directly for the current readings whenever both
/// apps are open, which gets data on screen immediately.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    /// Set on the watch to receive incoming readings.
    var onReadings: (([GlucoseReading]) -> Void)?
    /// Set on the watch to receive the phone's current thresholds (low, high, urgentLow, urgentHigh).
    var onThresholds: ((Int, Int, Int, Int) -> Void)?
    /// Set on the watch to receive the active sensor label ("G4"/"G6"/"G7").
    var onSensor: ((String) -> Void)?
    /// Set on the watch to receive the watch-specific graph height.
    var onGraphHeight: ((Int) -> Void)?
    /// Set on the watch to receive the default time-scale (in hours) to open on.
    var onDefaultView: ((Int) -> Void)?

    private var latest: [[String: Any]] = []
    private var thr: [String: Int] = [:]
    private var sensor: String = ""
    private var graphH: Int = 0
    private var defaultView: Int = -1   // -1 unset; 0 = Last used; else hours (1/3/6/12/24)

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Phone: remember and push the latest readings to the watch.
    func send(_ readings: [GlucoseReading]) {
        latest = readings.suffix(288).map { encode($0) }
        pushContext()
    }

    /// Phone: remember and push the current alarm thresholds to the watch.
    func setThresholds(low: Int, high: Int, urgentLow: Int, urgentHigh: Int) {
        thr = ["low": low, "high": high, "ul": urgentLow, "uh": urgentHigh]
        pushContext()
    }

    /// Phone: remember and push the active sensor label to the watch.
    func setSensor(_ label: String) {
        sensor = label
        pushContext()
    }

    /// Phone: remember and push the watch-specific graph height.
    func setGraphHeight(_ h: Int) {
        graphH = h
        pushContext()
    }

    /// Phone: remember and push the default watch time-scale (0 = last used).
    func setDefaultView(_ hours: Int) {
        defaultView = hours
        pushContext()
    }

    /// Watch: ask the phone for the current readings (needs both apps active).
    func requestLatest() {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["request": "readings"], replyHandler: { [weak self] reply in
            self?.decode(reply)
        }, errorHandler: nil)
    }

    private func encode(_ r: GlucoseReading) -> [String: Any] {
        ["v": r.value, "d": r.date.timeIntervalSince1970, "t": r.trend.rawValue]
    }

    private func pushContext() {
        guard WCSession.default.activationState == .activated else { return }
        var ctx: [String: Any] = [:]
        if !latest.isEmpty { ctx["readings"] = latest }
        if !thr.isEmpty { ctx["thr"] = thr }
        if !sensor.isEmpty { ctx["sns"] = sensor }
        if graphH > 0 { ctx["gh"] = graphH }
        if defaultView >= 0 { ctx["dv"] = defaultView }
        guard !ctx.isEmpty else { return }
        try? WCSession.default.updateApplicationContext(ctx)
    }

    private func decode(_ ctx: [String: Any]) {
        // Apply thresholds first so a readings save on the watch uses fresh values.
        if let t = ctx["thr"] as? [String: Int],
           let low = t["low"], let high = t["high"], let ul = t["ul"], let uh = t["uh"] {
            DispatchQueue.main.async { self.onThresholds?(low, high, ul, uh) }
        }
        if let sns = ctx["sns"] as? String {
            DispatchQueue.main.async { self.onSensor?(sns) }
        }
        if let gh = ctx["gh"] as? Int {
            DispatchQueue.main.async { self.onGraphHeight?(gh) }
        }
        if let dv = ctx["dv"] as? Int {
            DispatchQueue.main.async { self.onDefaultView?(dv) }
        }
        guard let arr = ctx["readings"] as? [[String: Any]] else { return }
        let readings: [GlucoseReading] = arr.compactMap { e in
            guard let v = e["v"] as? Int, let d = e["d"] as? Double, let t = e["t"] as? String
            else { return nil }
            return GlucoseReading(value: v, date: Date(timeIntervalSince1970: d),
                                  trend: TrendDirection(rawValue: t) ?? .none)
        }
        guard !readings.isEmpty else { return }
        DispatchQueue.main.async { self.onReadings?(readings) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        decode(applicationContext)
    }

    /// Phone: answer the watch's request with the current readings.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        var reply: [String: Any] = ["readings": latest]
        if !thr.isEmpty { reply["thr"] = thr }
        if !sensor.isEmpty { reply["sns"] = sensor }
        if graphH > 0 { reply["gh"] = graphH }
        if defaultView >= 0 { reply["dv"] = defaultView }
        replyHandler(reply)
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        pushContext()                                   // phone: push stored readings
        decode(session.receivedApplicationContext)      // watch: pick up what's waiting
        requestLatest()                                 // watch: ask directly if reachable
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        pushContext()
        requestLatest()
    }

    #if os(iOS)
    func sessionWatchStateDidChange(_ session: WCSession) { pushContext() }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif
}
