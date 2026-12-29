import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif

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

/// Runs Juggluco's Libre 3 NFC activation/takeover on iOS. A fresh sensor
/// (state 1) is activated with 0xA0; a sensor already in use is taken over with
/// 0xA8, which moves its Bluetooth connection to this phone. The reply carries
/// the BLE pin and address. The activation command's CRC is the piece DiaBLE3
/// was missing (its 0xC1 error); this ports it exactly, verified against the
/// reference's own test vectors.
final class Libre3Activation: NSObject, ObservableObject {

    @Published var status: String = ""
    var onActivated: ((Libre3Credentials) -> Void)?

    /// A stable 32-bit receiver id for this install, reused across takeovers.
    private static let receiverKey = "libre3ReceiverID"
    static var receiverID: UInt32 {
        let d = UserDefaults.standard
        if let v = d.object(forKey: receiverKey) as? NSNumber { return v.uint32Value }
        let v = UInt32.random(in: 1...0xFFFF_FFFE)
        d.set(NSNumber(value: v), forKey: receiverKey)
        return v
    }

    // MARK: activation command (ported from dp_activation.hpp, CRC verified)

    static func bitrev8(_ x: UInt8) -> UInt8 {
        var b = x
        b = (b & 0xF0) >> 4 | (b & 0x0F) << 4
        b = (b & 0xCC) >> 2 | (b & 0x33) << 2
        b = (b & 0xAA) >> 1 | (b & 0x55) << 1
        return b
    }
    static func crc16dp(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(bitrev8(byte)) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1)
            }
        }
        return crc
    }
    /// The 10-byte metcrc: (time-1) LE, account LE, CRC16 LE.
    static func activationData(time: Int64, account: UInt32) -> [UInt8] {
        let a = UInt32(truncatingIfNeeded: time - 1)
        var bytes = withUnsafeBytes(of: a.littleEndian) { Array($0) }
            + withUnsafeBytes(of: account.littleEndian) { Array($0) }
        let crc = crc16dp(Array(bytes[0..<8]))
        bytes.append(UInt8(crc & 0xFF))
        bytes.append(UInt8(crc >> 8))
        return bytes
    }

    #if canImport(CoreNFC)
    private var session: NFCTagReaderSession?
    var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    func scan() {
        guard NFCTagReaderSession.readingAvailable else { set("This phone can't read NFC, or NFC is off."); return }
        session = NFCTagReaderSession(pollingOption: .iso15693, delegate: self, queue: nil)
        session?.alertMessage = "Hold the top of your phone to your Libre 3 sensor."
        session?.begin()
    }
    #else
    var isAvailable: Bool { false }
    func scan() { set("NFC isn't available in this build.") }
    #endif

    private func set(_ s: String) { DispatchQueue.main.async { self.status = s } }
}

#if canImport(CoreNFC)
extension Libre3Activation: NFCTagReaderSessionDelegate {

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) { set("Looking for a sensor…") }

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        set("Scan ended: \(error.localizedDescription)"); self.session = nil
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard case let .iso15693(tag)? = tags.first else {
            session.invalidate(errorMessage: "That isn't a Libre sensor."); return
        }
        session.connect(to: tags.first!) { [weak self] err in
            guard let self = self else { return }
            if let err = err { session.invalidate(errorMessage: "Couldn't connect: \(err.localizedDescription)"); return }
            self.runActivation(tag: tag, session: session)
        }
    }

    /// First command (0xA1) reads the sensor header; from its state we choose
    /// activate (0xA0) or takeover (0xA8) and send the CRC command; the reply
    /// carries the pin and BLE address.
    ///
    /// NOTE: the exact custom-command framing is the first thing to confirm from
    /// a real scan log. On iOS, Core NFC inserts the tag's manufacturer code, so
    /// the 0x7A Juggluco sends on Android is omitted here. If the first command
    /// returns an ISO-15693 error, the manufacturer byte is the place to look.
    private func runActivation(tag: NFCISO15693Tag, session: NFCTagReaderSession) {
        tag.customCommand(requestFlags: .highDataRate, customCommandCode: 0xA1, customRequestParameters: Data()) { [weak self] first, e1 in
            guard let self = self else { return }
            if let e1 = e1 { session.invalidate(errorMessage: "Read failed: \(e1.localizedDescription)"); return }
            let raw = [UInt8](first)
            guard let header = Self.parseHeader(raw) else {
                session.invalidate(errorMessage: "Couldn't read the sensor header."); return
            }
            let account = Self.receiverID
            let now = Int64(Date().timeIntervalSince1970.rounded())
            let metcrc = Self.activationData(time: now, account: account)
            // state 1 = fresh (activate); anything else = in use (takeover)
            let takeover = header.state != 1
            let code: UInt8 = takeover ? 0xA8 : 0xA0
            self.set(takeover ? "Taking over the sensor…" : "Activating the sensor…")

            tag.customCommand(requestFlags: .highDataRate, customCommandCode: Int(code), customRequestParameters: Data(metcrc)) { second, e2 in
                if let e2 = e2 {
                    session.invalidate(errorMessage: "Activation failed: \(e2.localizedDescription)"); return
                }
                guard let creds = Self.parseActivationReply([UInt8](second),
                                                             header: header, account: account) else {
                    session.invalidate(errorMessage: "The sensor rejected activation (account id).")
                    return
                }
                session.alertMessage = "Linked \(creds.serial)"
                session.invalidate()
                DispatchQueue.main.async {
                    self.status = "Linked \(creds.serial), pin captured, BLE \(creds.bleMAC)"
                    self.onActivated?(creds)
                }
            }
        }
    }

    // MARK: reply parsing (offsets from Juggluco nfc.cpp)

    struct Header { let securityVersion: UInt16; let state: UInt8; let serial: String }

    /// First reply: a lead byte, then 0xA5 padding, then the 26-byte firstnfc.
    static func parseHeader(_ raw: [UInt8]) -> Header? {
        guard raw.count >= 3 else { return nil }
        var i = 1
        while i < raw.count && raw[i] == 0xA5 { i += 1 }
        guard raw.count - i >= 26 else { return nil }
        let s = Array(raw[i..<i + 26])
        let secVersion = UInt16(s[0]) | (UInt16(s[1]) << 8)
        let state = s[14]
        let serial = String(bytes: s[15..<24], encoding: .ascii)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0 ")) ?? ""
        return Header(securityVersion: secVersion, state: state, serial: serial)
    }

    /// Activation reply (19 bytes): zero, response[2], deviceAddress[6],
    /// pin u32, activationTime u32, crc16. An error reply is shorter.
    static func parseActivationReply(_ raw: [UInt8], header: Header, account: UInt32) -> Libre3Credentials? {
        guard raw.count >= 17 else { return nil }                 // 19 incl crc; be lenient on trailer
        let addr = Array(raw[3..<9])
        let pin = UInt32(raw[9]) | (UInt32(raw[10]) << 8) | (UInt32(raw[11]) << 16) | (UInt32(raw[12]) << 24)
        let act = UInt32(raw[13]) | (UInt32(raw[14]) << 8) | (UInt32(raw[15]) << 16) | (UInt32(raw[16]) << 24)
        return Libre3Credentials(serial: header.serial,
                                 securityVersion: header.securityVersion,
                                 pin: pin, bleAddress: addr, activationTime: act,
                                 receiverID: account, savedAuthorization: nil)
    }
}
#endif
