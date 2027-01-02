import Foundation

/// What the NFC activation yields: everything the Bluetooth handshake needs.
/// The pin and BLE address only exist after a successful activate/takeover.
struct Libre3Credentials: Codable, Equatable {
    var serial: String
    var securityVersion: UInt16
    var pin: UInt32              // the BLE pin from the activation reply
    var bleAddress: [UInt8]      // 6 bytes, sensor order
    var activationTime: UInt32
    var receiverID: UInt32       // the account id we activated/took over with
    var savedAuthorization: Data? = nil
    var wearMinutes: UInt16? = nil   // rated life, read from the sensor itself

    /// Activation time as a date, or nil if the value isn't plausible.
    var startDate: Date? {
        let d = Date(timeIntervalSince1970: Double(activationTime))
        guard activationTime > 1_577_836_800, d < Date().addingTimeInterval(86400) else { return nil }
        return d
    }
    var wearSeconds: TimeInterval? {
        guard let m = wearMinutes, m >= 1440, m <= 43200 else { return nil }
        return Double(m) * 60
    }

    /// BLE MAC as iOS shows it (reversed from the sensor's byte order).
    var bleMAC: String { bleAddress.reversed().map { String(format: "%02X", $0) }.joined(separator: ":") }
}

