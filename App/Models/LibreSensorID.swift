import Foundation

/// Identity read from a Libre sensor over NFC: the basis for a direct
/// Bluetooth connection. Lives in App/Models so both the app and the widget
/// target (which share AppSettings) can see it.
struct LibreSensorID: Codable, Equatable {
    var uid: [UInt8]            // 8-byte tag UID, as read
    var patchInfo: [UInt8]      // family/region/firmware bytes
    var serial: String          // human-readable sensor serial
    var family: String          // "Libre 3", "Libre 2", etc. (best guess from patchInfo)

    var uidHex: String { uid.map { String(format: "%02X", $0) }.joined() }
    var patchHex: String { patchInfo.map { String(format: "%02X", $0) }.joined() }
}
