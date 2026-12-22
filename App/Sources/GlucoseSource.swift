import Foundation

/// Anything that produces glucose readings. The simulator and the real
/// G6 / G7 Bluetooth layers both conform to this, so the UI never changes
/// when we swap one for another.
protocol GlucoseSource: AnyObject {
    var displayName: String { get }
    func start(into store: GlucoseStore)
    func stop()
}
