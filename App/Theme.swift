import SwiftUI

/// Colors tuned to the Dexcom G6 look, with light and dark variants.
enum Theme {
    // Range states for the number and teardrop ring.
    enum Range { case urgentLow, low, inRange, high }

    static func range(for value: Int, settings: AppSettings) -> Range {
        if value <= settings.urgentLow { return .urgentLow }
        if value < settings.low { return .low }
        if value > settings.high { return .high }
        return .inRange
    }

    // Teardrop / number tint by range.
    static func tint(_ r: Range) -> Color {
        switch r {
        case .urgentLow: return Color(red: 0.82, green: 0.09, blue: 0.11)   // red
        case .low:       return Color(red: 0.90, green: 0.20, blue: 0.22)   // soft red
        case .inRange:   return Color(red: 0.56, green: 0.56, blue: 0.58)   // gray
        case .high:      return Color(red: 0.91, green: 0.64, blue: 0.24)   // amber
        }
    }

    // Graph band fills.
    static func highBand(_ dark: Bool) -> Color {
        dark ? Color(red: 0.20, green: 0.16, blue: 0.08) : Color(red: 1.0, green: 0.96, blue: 0.88)
    }
    static func targetBand(_ dark: Bool) -> Color {
        dark ? Color(red: 0.17, green: 0.17, blue: 0.18) : Color(red: 0.91, green: 0.91, blue: 0.92)
    }
    static func lowBand(_ dark: Bool) -> Color {
        dark ? Color(red: 0.22, green: 0.10, blue: 0.11) : Color(red: 0.98, green: 0.89, blue: 0.90)
    }

    static func dot(_ dark: Bool) -> Color { dark ? .white : .black }
    static func background(_ dark: Bool) -> Color { dark ? .black : .white }
    static func primaryText(_ dark: Bool) -> Color { dark ? .white : Color(red: 0.23, green: 0.23, blue: 0.25) }
    static func secondaryText(_ dark: Bool) -> Color { dark ? Color(white: 0.6) : Color(white: 0.55) }
    static func innerDisc(_ dark: Bool) -> Color { dark ? Color(white: 0.16) : Color(red: 0.91, green: 0.91, blue: 0.92) }
}
