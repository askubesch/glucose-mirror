import Foundation

/// The 4-digit code printed on a G6 sensor. Each valid code maps to two
/// calibration values that go to the transmitter inside the session start
/// message. Table from xDrip's G6CalibrationParameters.
enum G6SensorCode {
    private static let table: [String: (UInt16, UInt16)] = [
        "5915": (3100, 3600), "9759": (3100, 3600),
        "5917": (3000, 3500), "9357": (3000, 3500),
        "5931": (2900, 3400), "9137": (2900, 3400),
        "5937": (2800, 3300), "7197": (2800, 3300),
        "5951": (3100, 3500), "9517": (3100, 3500),
        "5955": (3000, 3400), "9179": (3000, 3400),
        "7171": (2700, 3300), "7539": (2700, 3300),
        "9117": (2700, 3200), "7135": (2700, 3200),
        "9159": (2600, 3200), "5397": (2600, 3200),
        "9311": (2600, 3100), "5391": (2600, 3100),
        "9371": (2500, 3100), "5375": (2500, 3100),
        "9515": (2500, 3000), "5795": (2500, 3000),
        "9551": (2400, 3000), "5317": (2400, 3000),
        "9577": (2400, 2900), "5177": (2400, 2900),
        "9713": (2300, 2900), "5171": (2300, 2900)
    ]

    static func parameters(for code: String) -> (UInt16, UInt16)? {
        table[code.trimmingCharacters(in: .whitespaces)]
    }
    static func isValid(_ code: String) -> Bool { parameters(for: code) != nil }
}
