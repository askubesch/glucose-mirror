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

    private var latest: [[String: Any]] = []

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
        guard WCSession.default.activationState == .activated, !latest.isEmpty else { return }
        try? WCSession.default.updateApplicationContext(["readings": latest])
    }

    private func decode(_ ctx: [String: Any]) {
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
        replyHandler(["readings": latest])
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
