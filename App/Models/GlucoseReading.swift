import Foundation

/// A single glucose value from the sensor.
struct GlucoseReading: Identifiable, Equatable {
    let id = UUID()
    let value: Int          // mg/dL
    let date: Date
    let trend: TrendDirection

    static func == (lhs: GlucoseReading, rhs: GlucoseReading) -> Bool {
        lhs.value == rhs.value && lhs.date == rhs.date && lhs.trend == rhs.trend
    }
}

/// Dexcom-style trend directions. The angle drives the pointer rotation.
enum TrendDirection: String, CaseIterable {
    case doubleUp
    case singleUp
    case fortyFiveUp
    case flat
    case fortyFiveDown
    case singleDown
    case doubleDown
    case none

    /// Rotation in degrees for the teardrop pointer (0 = pointing right / flat).
    var pointerAngle: Double {
        switch self {
        case .doubleUp, .singleUp: return -90
        case .fortyFiveUp:         return -45
        case .flat:                return 0
        case .fortyFiveDown:       return 45
        case .singleDown, .doubleDown: return 90
        case .none:                return 0
        }
    }

    var isDouble: Bool { self == .doubleUp || self == .doubleDown }
}
