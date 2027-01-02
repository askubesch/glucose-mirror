import ActivityKit
import Foundation

/// Shared between the app (which starts and updates the activity) and the iOS
/// widget extension (which draws it). Kept out of App/Models so the watchOS
/// targets, where ActivityKit does not exist, never try to compile it.
@available(iOS 16.1, *)
struct GlucoseActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var value: Int
        var trendRaw: String
        var date: Date
        var low: Int
        var high: Int
    }
    var title: String
}
