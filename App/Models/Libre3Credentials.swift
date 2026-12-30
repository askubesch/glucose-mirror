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

    /// BLE MAC as iOS shows it (reversed from the sensor's byte order).
    var bleMAC: String { bleAddress.reversed().map { String(format: "%02X", $0) }.joined(separator: ":") }
}

