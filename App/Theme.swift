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
        case .inRange:   return Color(red: 0.569, green: 0.569, blue: 0.584) // gray #919195
        case .high:      return Color(red: 0.91, green: 0.64, blue: 0.24)   // amber
        }
    }

    // Low is a bright red; very low (urgent) is a deeper red. Same in light and dark.
    static let lowRed = Color(red: 0.96, green: 0.19, blue: 0.19)
    static let veryLowRed = Color(red: 0.74, green: 0.03, blue: 0.08)

    // High yellow: Nightscout yellow in dark mode, the Dexcom app's yellow in light.
    static func highYellow(_ dark: Bool) -> Color {
        dark ? Color(red: 1.0, green: 0.82, blue: 0.0)
             : Color(red: 0.95, green: 0.72, blue: 0.09)
    }

    // Very high (at or above the urgent-high level) is red, like the real G6.
    static let veryHighRed = Color(red: 0.90, green: 0.20, blue: 0.20)

    // The teardrop's INNER disc color by range (the outer teardrop stays gray).
    static func teardropDisc(for value: Int, settings: AppSettings, dark: Bool) -> Color {
        if value >= settings.urgentHigh { return veryHighRed }
        switch range(for: value, settings: settings) {
        case .urgentLow: return veryLowRed
        case .low:       return lowRed
        case .high:      return highYellow(dark)
        case .inRange:   return ((dark && settings.greenInRange) || (!dark && settings.greenInRangeLight))
                                ? Color(red: 0.26, green: 0.70, blue: 0.30)   // green in-range circle
                                : innerDisc(dark)
        }
    }

    // Number color that stays readable on that disc. On a colored disc the number
    // is black in dark mode, white in light, matching the real G6.
    static func teardropNumber(for value: Int, settings: AppSettings, dark: Bool) -> Color {
        if !dark { return settings.teardropNumberWhiteLight ? .white : .black }
        switch range(for: value, settings: settings) {
        case .inRange:
            if dark && settings.greenInRange { return .black }
            if !dark && settings.greenInRangeLight { return .white }
            return dark ? .white : primaryText(false)
        default:       return dark ? .black : .white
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

    // Nightscout-style value coloring, used for dots and the number in dark mode.
    // green in range, yellow just outside, red past the urgent cutoffs.
    static func nightscout(for value: Int, settings: AppSettings) -> Color {
        if value < settings.urgentLow || value > settings.urgentHigh {
            return Color(red: 0.627, green: 0.067, blue: 0.106) // red #A0111B
        }
        if value < settings.low || value > settings.high {
            return Color(red: 1.0, green: 0.82, blue: 0.0)      // yellow
        }
        return Color(red: 0.333, green: 0.651, blue: 0.090)     // green #55A617
    }

    static func dot(_ dark: Bool) -> Color { dark ? .white : .black }
    static func background(_ dark: Bool) -> Color { dark ? .black : .white }
    static func primaryText(_ dark: Bool) -> Color { dark ? .white : Color(red: 0.23, green: 0.23, blue: 0.25) }
    static func secondaryText(_ dark: Bool) -> Color { dark ? Color(white: 0.6) : Color(white: 0.55) }
    static func innerDisc(_ dark: Bool) -> Color { dark ? Color(white: 0.10) : Color(red: 0.859, green: 0.859, blue: 0.859) }
}
