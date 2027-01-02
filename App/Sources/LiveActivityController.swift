import Foundation
import ActivityKit

/// Starts, updates, and ends the Lock Screen Live Activity. Driven from the data
/// layer so it updates on every reading, background included.
final class LiveActivityController {
    static let shared = LiveActivityController()
    private init() {}

    // Held as Any? so the stored property needs no availability attribute.
    private var current: Any?

    func push(value: Int, trendRaw: String, date: Date, low: Int, high: Int, enabled: Bool) {
        if #available(iOS 16.2, *) {
            guard enabled else { endNow(); return }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let state = GlucoseActivityAttributes.ContentState(value: value, trendRaw: trendRaw,
                                                               date: date, low: low, high: high)
            let content = ActivityContent(state: state, staleDate: date.addingTimeInterval(20 * 60))
            if let a = current as? Activity<GlucoseActivityAttributes> {
                Task { await a.update(content) }
            } else {
                do {
                    current = try Activity.request(attributes: GlucoseActivityAttributes(title: "Gluco"),
                                                   content: content)
                } catch {
                    current = nil
                }
            }
        }
    }

    func endNow() {
        if #available(iOS 16.2, *) {
            if let a = current as? Activity<GlucoseActivityAttributes> {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
            current = nil
        }
    }
}
