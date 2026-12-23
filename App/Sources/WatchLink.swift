import Foundation
import WatchConnectivity

/// Sends the phone's readings to the watch (and receives them on the watch) so
/// the watch mirrors the live data. Uses application context, which always
/// carries the latest state and reaches the watch even after it wakes.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    /// Set on the watch to receive incoming readings.
    var onReadings: (([GlucoseReading]) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Phone: push the latest readings to the watch.
    func send(_ readings: [GlucoseReading]) {
        guard WCSession.default.activationState == .activated else { return }
        let arr = readings.suffix(288).map { r -> [String: Any] in
            ["v": r.value, "d": r.date.timeIntervalSince1970, "t": r.trend.rawValue]
        }
        try? WCSession.default.updateApplicationContext(["readings": arr])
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
        // On the watch, pick up whatever context is already waiting.
        decode(session.receivedApplicationContext)
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif
}
