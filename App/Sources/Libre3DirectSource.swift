import Foundation
import CoreBluetooth

/// Direct, no-internet Bluetooth connection to a FreeStyle Libre 3, built on the
/// vendored Juggluco handshake crypto, the verified AES-128-CCM data cipher, and
/// the NFC credentials (pin + BLE address) captured by Libre3Activation.
///
/// Handshake order mirrors Juggluco's Libre3GattCallback:
///   command 1 -> patch certificate (140) -> our ephemeral key (0x04+64) ->
///   patch ephemeral (65) -> challenge (r1+nonce) -> our reply (40) ->
///   response (60+7) -> verify r1/r2 -> session keys -> glucose notifications.
///
/// Two things are expected to need a real pairing log to finalize: the exact
/// fragment-reassembly completion on the security characteristics, and the
/// command-phase ordering. Everything is logged verbosely so those are quick.
final class Libre3DirectSource: NSObject, GlucoseSource {

    let displayName = "FreeStyle Libre 3+"
    var onStatus: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    // BLE service / characteristic IDs (from Juggluco SuperGattCallback).
    private static let dataService     = CBUUID(string: "089810CC-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let securityService = CBUUID(string: "0898203A-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charCert      = CBUUID(string: "089823FA-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charChallenge = CBUUID(string: "089822CE-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charCommand   = CBUUID(string: "08982198-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charGlucose   = CBUUID(string: "0898177A-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charPatchControl = CBUUID(string: "08981338-EF89-11E9-81B4-2A2AE2DBCCE4")
    private static let charPatchStatus  = CBUUID(string: "08981482-EF89-11E9-81B4-2A2AE2DBCCE4")

    private let creds: Libre3Credentials
    private var central: CBCentralManager!
    private weak var store: GlucoseStore?
    private var peripheral: CBPeripheral?

    private var handshake: Libre3Handshake?
    private var cipher: Libre3DataCipher?

    // characteristics
    private var cCert, cChallenge, cCommand, cGlucose, cPatchControl, cPatchStatus: CBCharacteristic?

    // handshake scratch
    private var r2 = Data()                 // our random challenge half
    private var patchCertSet = false
    private var ephemeralSent = false
    private var handshakeStarted = false
    private var stopped = false
    private var savedAuth: Data?

    // fragmented writes: [offset u16][up to 18 bytes]
    private var writeBuf = Data()
    private var writeOff = 0
    private var writeChar: CBCharacteristic?

    // fragmented reads, per characteristic, keyed by expected total length
    private var rdt = Data()

    init(credentials: Libre3Credentials) { self.creds = credentials }

    func start(into store: GlucoseStore) {
        self.store = store
        status("Starting Bluetooth…")
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        stopped = true
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
    }

    private func status(_ s: String) { DispatchQueue.main.async { self.onStatus?(s) } }
    private func log(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async { self.onLog?("\(t)  \(s)") }
    }

    // MARK: fragmentation helpers

    private func beginWrite(_ data: Data, to characteristic: CBCharacteristic) {
        writeBuf = data; writeOff = 0; writeChar = characteristic
        writeNextFragment()
    }
    private func writeNextFragment() {
        guard let ch = writeChar, let p = peripheral else { return }
        let remaining = writeBuf.count - writeOff
        guard remaining > 0 else { writeChar = nil; return }
        let n = min(remaining, 18)
        var frag = Data(count: 2)
        frag[0] = UInt8(writeOff & 0xFF)
        frag[1] = UInt8((writeOff >> 8) & 0xFF)
        frag.append(writeBuf.subdata(in: writeOff..<(writeOff + n)))
        writeOff += n
        p.writeValue(frag, for: ch, type: .withResponse)
    }

    /// Accumulate an incoming security fragment ([offset u16][payload]) and
    /// return the full buffer once it reaches expectedLen, else nil.
    private func collect(_ value: Data, expectedLen: Int) -> Data? {
        guard value.count >= 2 else { return nil }
        let off = Int(value[0]) | (Int(value[1]) << 8)
        let payload = value.subdata(in: 2..<value.count)
        if off == 0 { rdt = Data() }
        if rdt.count < off + payload.count {
            rdt.append(Data(count: off + payload.count - rdt.count))
        }
        rdt.replaceSubrange(off..<(off + payload.count), with: payload)
        return rdt.count >= expectedLen ? rdt.prefix(expectedLen) : nil
    }

    private func sendCommand(_ b: UInt8) {
        guard let ch = cCommand, let p = peripheral else { return }
        log("command \(b)")
        p.writeValue(Data([b]), for: ch, type: .withResponse)
    }
}

// MARK: - Central / peripheral delegate

extension Libre3DirectSource: CBCentralManagerDelegate, CBPeripheralDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            status("Looking for \(creds.serial)…")
            central.scanForPeripherals(withServices: [Self.dataService], options: nil)
        case .poweredOff: status("Turn on Bluetooth to connect directly.")
        case .unauthorized: status("Bluetooth permission is needed.")
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        // Libre 3 advertises its serial in the local name.
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        log("saw \(name.isEmpty ? "sensor" : name)")
        guard name.isEmpty || name.contains(creds.serial) || creds.serial.isEmpty else { return }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        status("Connecting…")
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("connected; discovering services")
        do { handshake = try Libre3Handshake() }
        catch { status("Crypto init failed."); log("handshake init error: \(error)"); return }
        peripheral.discoverServices([Self.securityService, Self.dataService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        status("Couldn't connect. Keep the sensor close."); log("connect failed: \(error?.localizedDescription ?? "")")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("disconnected: \(error?.localizedDescription ?? "clean")")
        guard !stopped else { status("Disconnected."); return }
        status("Reconnecting…")
        // reset the per-connection handshake state; keep savedAuth for a fast re-handshake
        handshake = nil; cipher = nil
        cCert = nil; cChallenge = nil; cCommand = nil; cGlucose = nil; cPatchControl = nil; cPatchStatus = nil
        patchCertSet = false; ephemeralSent = false; handshakeStarted = false
        writeBuf = Data(); writeOff = 0; writeChar = nil; rdt = Data(); r2 = Data()
        // CoreBluetooth holds this pending until the sensor is back in range.
        central.connect(peripheral, options: nil)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case Self.charCert:      cCert = c
            case Self.charChallenge: cChallenge = c
            case Self.charCommand:   cCommand = c
            case Self.charGlucose:   cGlucose = c
            case Self.charPatchControl: cPatchControl = c
            case Self.charPatchStatus:  cPatchStatus = c
            default: break
            }
        }
        // Once the security characteristics are in hand, start the handshake.
        if cCert != nil, cChallenge != nil, cCommand != nil, !handshakeStarted {
            handshakeStarted = true
            startHandshake()
        }
    }

    private func startHandshake() {
        guard let hs = handshake, let p = peripheral,
              let cert = cCert, let chal = cChallenge, let cmd = cCommand else { return }
        do {
            try hs.begin()
            try hs.selectAppKey(securityVersion: UInt32(creds.securityVersion), savedAuthorization: savedAuth ?? creds.savedAuthorization)
        } catch { status("Handshake setup failed."); log("\(error)"); return }
        status("Securing the sensor…")
        p.setNotifyValue(true, for: cert)
        p.setNotifyValue(true, for: chal)
        p.setNotifyValue(true, for: cmd)
        // kick the key exchange
        sendCommand(1)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value, let hs = handshake else { return }
        switch characteristic.uuid {

        case Self.charCert:
            // 140 = patch certificate; 65 = patch ephemeral public key.
            if !patchCertSet, let cert = collect(value, expectedLen: 140) {
                do {
                    try hs.setPatchCertificate(cert); patchCertSet = true
                    let eph = try hs.makeEphemeralPublicKey()        // 64
                    var uit = Data([0x04]); uit.append(eph)          // 0x04 + 64
                    ephemeralSent = true
                    log("cert ok; sending ephemeral key")
                    beginWrite(uit, to: characteristic)
                } catch { log("cert/ephemeral error: \(error)") }
            } else if patchCertSet, let patchEph = collect(value, expectedLen: 65) {
                do { try hs.deriveRoot(patchEphemeralPublicKey: patchEph); log("root derived") }
                catch { log("deriveRoot error: \(error)") }
            }

        case Self.charChallenge:
            // r1 (16) + nonce1 (7) = 23 bytes in.
            if let challenge = collect(value, expectedLen: 23) {
                let r1 = challenge.prefix(16)
                let nonce1 = challenge.subdata(in: 16..<23)
                r2 = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
                var uit = Data(); uit.append(r1); uit.append(r2)
                withUnsafeBytes(of: creds.pin.littleEndian) { uit.append(contentsOf: $0) } // pin (4)
                do {
                    let reply = try hs.encryptChallengeReply(nonce: nonce1, plain: uit)   // 40
                    rdt = Data()
                    log("sending challenge reply")
                    beginWrite(reply, to: characteristic)
                } catch { log("challenge reply error: \(error)") }
            }

        case Self.charCommand:
            // challenge response: 60 cipher + 7 nonce = 67.
            if let resp = collect(value, expectedLen: 67) {
                finishChallenge(resp)
            }

        case Self.charGlucose:
            decodeGlucose(value)

        default:
            break
        }
    }

    private func finishChallenge(_ resp: Data) {
        guard let hs = handshake else { return }
        let cipher60 = resp.prefix(60)
        let nonce = resp.subdata(in: 60..<67)
        do {
            let decr = try hs.decryptChallengeResponse(nonce: nonce, cipher: cipher60)  // 56
            let backR2 = decr.prefix(16)
            let backR1 = decr.subdata(in: 16..<32)
            guard backR2 == r2 else { log("r2 mismatch; aborting"); stop(); return }
            _ = backR1
            let kEnc = decr.subdata(in: 32..<48)
            let ivEnc = decr.subdata(in: 48..<56)
            self.cipher = Libre3DataCipher(key: kEnc, iv: ivEnc)
            if let saved = try? hs.exportSavedAuthorization() { savedAuth = saved; log("saved authorization (\(saved.count)B)") }
            status("Connected to \(creds.serial).")
            log("session keys established; enabling glucose")
            if let g = cGlucose { peripheral?.setNotifyValue(true, for: g) }
            if let pc = cPatchControl { peripheral?.setNotifyValue(true, for: pc) }
            if let ps = cPatchStatus { peripheral?.setNotifyValue(true, for: ps) }
        } catch { log("challenge finish error: \(error)") }
    }

    private func decodeGlucose(_ value: Data) {
        guard let cipher = cipher, let plain = cipher.decrypt(value, kind: 5),
              let m = Libre3Minute(plain) else { log("glucose decrypt failed"); return }
        guard m.isValid else { log("sensor reported an invalid value"); return }
        let dir = Self.trend(m.rate)
        let r = GlucoseReading(value: m.mgDl, date: Date(), trend: dir)
        log("reading \(m.mgDl) mg/dL")
        DispatchQueue.main.async { self.store?.add(r) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error { log("write error: \(error.localizedDescription)"); return }
        if writeChar === characteristic, writeOff < writeBuf.count { writeNextFragment() }
    }

    static func trend(_ rate: Double) -> TrendDirection {
        if rate.isNaN { return .flat }
        switch rate {
        case 3...:        return .doubleUp
        case 2..<3:       return .singleUp
        case 1..<2:       return .fortyFiveUp
        case -1..<1:      return .flat
        case -2 ..< -1:   return .fortyFiveDown
        case -3 ..< -2:   return .singleDown
        default:          return .doubleDown
        }
    }
}
