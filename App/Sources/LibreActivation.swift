import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif

/// What an NFC scan of a Libre sensor produces: the identity the direct
/// Bluetooth connection is built from.
struct LibreSensorID: Codable, Equatable {
    var uid: [UInt8]            // 8-byte tag UID, little-endian as read
    var patchInfo: [UInt8]      // family/region/firmware bytes
    var serial: String          // human-readable sensor serial
    var family: String          // "Libre 3", "Libre 2", etc. (best guess from patchInfo)

    var uidHex: String { uid.map { String(format: "%02X", $0) }.joined() }
    var patchHex: String { patchInfo.map { String(format: "%02X", $0) }.joined() }
}

/// Core NFC reader for FreeStyle Libre sensors. Tapping the sensor reads the
/// UID and patchInfo over ISO-15693. That identity is step one of a direct
/// Bluetooth connection: the BLE key handshake (the hard, reverse-engineered
/// part) is built on top of it next. On its own this proves the phone can see
/// and identify your sensor over NFC.
final class LibreActivation: NSObject, ObservableObject {

    @Published var status: String = ""
    @Published var lastID: LibreSensorID?

    /// Called on the main thread when a scan yields a sensor identity.
    var onScanned: ((LibreSensorID) -> Void)?

    #if canImport(CoreNFC)
    private var session: NFCTagReaderSession?

    var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    func scan() {
        guard NFCTagReaderSession.readingAvailable else {
            set("This phone can't read NFC, or NFC is off.")
            return
        }
        session = NFCTagReaderSession(pollingOption: .iso15693, delegate: self, queue: nil)
        session?.alertMessage = "Hold the top of your phone to your Libre sensor."
        session?.begin()
    }
    #else
    var isAvailable: Bool { false }
    func scan() { set("NFC isn't available in this build.") }
    #endif

    private func set(_ s: String) { DispatchQueue.main.async { self.status = s } }

    /// Best-effort family label from the first patchInfo byte.
    static func family(forPatch p: [UInt8]) -> String {
        guard let b = p.first else { return "Libre" }
        switch b {
        case 0xDF, 0xA2: return "Libre 1"
        case 0x9D, 0xC5, 0x76: return "Libre 2"
        case 0x23, 0x25, 0x27: return "Libre 3"
        default: return "Libre"
        }
    }

    /// Libre serial from the UID + patchInfo (base-32 scheme used across the
    /// family). Returns the UID hex if decoding doesn't apply cleanly.
    static func serial(uid: [UInt8], patchInfo: [UInt8]) -> String {
        guard uid.count == 8 else { return uid.map { String(format: "%02X", $0) }.joined() }
        let table = Array("0123456789ACDEFGHJKLMNPQRTUVWXYZ")
        var bytes = Array(uid[2...7].reversed())    // the serial encodes UID bytes 2…7
        var out = ""
        // prefix letter by sensor family
        let prefix: String
        switch patchInfo.first {
        case 0x23, 0x25, 0x27: prefix = "3"          // Libre 3
        case 0x9D, 0xC5, 0x76: prefix = "0"          // Libre 2
        default: prefix = "0"
        }
        bytes.insert(0x00, at: 0)
        // pack to 5-bit groups, map through the table
        var bitBuffer = 0, bitCount = 0
        for b in bytes {
            bitBuffer = (bitBuffer << 8) | Int(b)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                let idx = (bitBuffer >> bitCount) & 0x1F
                out.append(table[idx])
            }
        }
        let body = String(out.prefix(9))
        return prefix + body
    }
}

#if canImport(CoreNFC)
extension LibreActivation: NFCTagReaderSessionDelegate {

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {
        set("Looking for a sensor…")
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        set("Scan ended: \(error.localizedDescription)")
        self.session = nil
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard case let .iso15693(tag)? = tags.first else {
            session.invalidate(errorMessage: "That isn't a Libre sensor.")
            return
        }
        session.connect(to: tags.first!) { [weak self] err in
            guard let self = self else { return }
            if let err = err {
                session.invalidate(errorMessage: "Couldn't connect: \(err.localizedDescription)")
                return
            }
            // UID comes straight off the tag (reverse to the sensor's own order).
            let uid = Array(tag.identifier.reversed())

            // patchInfo via the family's custom command (0xA1 / manufacturer 0x07).
            tag.customCommand(requestFlags: .highDataRate,
                              customCommandCode: 0xA1,
                              customRequestParameters: Data([0x07])) { data, patchErr in
                let patch: [UInt8] = patchErr == nil ? [UInt8](data) : []
                let fam = Self.family(forPatch: patch)
                let serial = Self.serial(uid: uid, patchInfo: patch)
                let id = LibreSensorID(uid: uid, patchInfo: patch, serial: serial, family: fam)
                session.alertMessage = "Found \(fam): \(serial)"
                session.invalidate()
                DispatchQueue.main.async {
                    self.lastID = id
                    self.status = patch.isEmpty
                        ? "Read \(fam), UID \(id.uidHex). (patchInfo unavailable; needed for the key step.)"
                        : "Read \(fam): \(serial)"
                    self.onScanned?(id)
                }
            }
        }
    }
}
#endif
