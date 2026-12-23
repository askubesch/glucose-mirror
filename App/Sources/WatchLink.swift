import Foundation
import WatchConnectivity

/// Sends the phone's readings to the watch (and receives them on the watch) so
/// the watch mirrors the live data. Uses application context, which carries the
/// latest state and reaches the watch even after it wakes. The phone re-pushes
/// whenever the session activates or the watch becomes reachable, so a reading
/// that arrived before the watch was ready still gets delivered.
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
        latest = readings.suffix(288).map { r -> [String: Any] in
            ["v": r.value, "d": r.date.timeIntervalSince1970, "t": r.trend.rawValue]
        }
        pushContext()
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

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        pushContext()                                   // phone: resend stored readings
        decode(session.receivedApplicationContext)      // watch: pick up what's waiting
    }

    func sessionReachabilityDidChange(_ session: WCSession) { pushContext() }

    #if os(iOS)
    func sessionWatchStateDidChange(_ session: WCSession) { pushContext() }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif
}
