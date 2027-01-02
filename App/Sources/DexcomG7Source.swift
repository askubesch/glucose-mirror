import Foundation
import CoreBluetooth

/// Native direct Bluetooth connection to a Dexcom G7 / ONE+ sensor. No internet.
///
/// The G7 uses the same Bluetooth service and characteristics as the G6 family,
/// but its sign-on is a J-PAKE (password-authenticated) handshake keyed on the
/// sensor's 4-digit pairing code, not the serial-and-scramble the G6 uses. That
/// handshake needs elliptic-curve point math the system crypto doesn't expose,
/// so it lives in its own module, G7Authenticator, ported from the proven open
/// driver and verified on a real G7.
///
/// Everything else here is complete: scan, connect, characteristic setup, the
/// pairing opcode flow, and glucose parsing. Bluetooth can't be tested
/// off-device, and there's no G7 running yet, so this is a first pass to bring
/// up against a live sensor. Every step writes to the Transmitter log.
final class DexcomG7Source: NSObject, GlucoseSource {

    let displayName = "Dexcom G7"
    var onStatus: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private let pairingCode: String          // 4-digit code from the applicator
    private weak var store: GlucoseStore?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var authChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?
    private var backfillChar: CBCharacteristic?

    private var auth: G7Authenticator?
    private var previous: GlucoseReading?

    // Shared Dexcom CGM service; G7 uses the same UUIDs as the G6 family.
    private let advertServiceUUID = CBUUID(string: "FEBC")
    private let cgmServiceUUID     = CBUUID(string: "F8083532-849E-531C-C594-30F1F86A4EA5")
    private let controlUUID        = CBUUID(string: "F8083534-849E-531C-C594-30F1F86A4EA5")
    private let authenticationUUID = CBUUID(string: "F8083535-849E-531C-C594-30F1F86A4EA5")
    private let backfillUUID       = CBUUID(string: "F8083536-849E-531C-C594-30F1F86A4EA5")

    init(pairingCode: String) {
        self.pairingCode = pairingCode
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        log("Starting Bluetooth, looking for a G7 sensor")
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "gluco.g7.central"])
    }

    func stop() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        central?.stopScan(); peripheral = nil; central = nil
    }

    private func status(_ s: String) { DispatchQueue.main.async { self.onStatus?(s) } }
    private func log(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async { self.onLog?("\(t)  \(s)") }
    }

    private func beginScan() {
        guard central?.state == .poweredOn else { return }
        status("Scanning…"); log("Scanning for the G7")
        central?.scanForPeripherals(withServices: [advertServiceUUID], options: nil)
    }

    private func publish(glucose: Int) {
        let now = Date()
        var dir: TrendDirection = .flat
        if let prev = previous {
            let mins = now.timeIntervalSince(prev.date) / 60.0
            if mins > 0.5 {
                let rate = Double(glucose - prev.value) / mins
                switch rate {
                case 3...: dir = .doubleUp
                case 2..<3: dir = .singleUp
                case 1..<2: dir = .fortyFiveUp
                case -1...1: dir = .flat
                case -2 ..< -1: dir = .fortyFiveDown
                case -3 ..< -2: dir = .singleDown
                default: dir = .doubleDown
                }
            }
        }
        let r = GlucoseReading(value: glucose, date: now, trend: dir)
        previous = r
        DispatchQueue.main.async { self.store?.add(r); self.status("Connected to \(self.displayName)") }
        log("Reading \(glucose) mg/dL")
    }

    private func requestGlucose() {
        guard let control = controlChar else { return }
        peripheral?.setNotifyValue(true, for: control)
        // G7 one-byte glucose request (EGlucoseTx).
        log("Requesting glucose")
        peripheral?.writeValue(Data([0x4e]), for: control, type: .withResponse)
    }

    /// G7 glucose record. Offsets are brought up against a live sensor; raw
    /// bytes are logged so the layout can be confirmed on first connection.
    private func parseGlucose(_ data: Data) {
        // Layout from G7SensorKit: age at 10, glucose at 12, state at 14 (6 = ok).
        guard data.count >= 19, data[0] == 0x4e, data[1] == 0 else { log("Short glucose message (\(data.count))"); return }
        let raw = UInt16(data[12]) | (UInt16(data[13]) << 8)
        let value = Int(raw & 0x0FFF)
        if raw != 0xFFFF && data[14] == 6 { publish(glucose: value) }
        else { log("Glucose bytes: \(data.map { String(format: "%02x", $0) }.joined())") }
    }
}

extension DexcomG7Source: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: log("Bluetooth on"); beginScan()
        case .poweredOff: status("Turn Bluetooth on")
        case .unauthorized: status("Allow Bluetooth for Gluco in Settings")
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = ps.first {
            peripheral = p; p.delegate = self; log("Restored G7 connection")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        // The G7 advertises as "DXCM" plus two characters.
        guard name.uppercased().hasPrefix("DXCM") else { return }
        log("Found \(name)"); central.stopScan()
        self.peripheral = peripheral; peripheral.delegate = self
        status("Connecting…"); central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected, finding services"); peripheral.discoverServices([cgmServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("Disconnected\(error != nil ? ": \(error!.localizedDescription)" : "")")
        authChar = nil; controlChar = nil; auth = nil; beginScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("Connect failed"); beginScan()
    }
}

extension DexcomG7Source: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == cgmServiceUUID }) else {
            log("CGM service not found"); return
        }
        peripheral.discoverCharacteristics([controlUUID, authenticationUUID, backfillUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case authenticationUUID: authChar = c
            case controlUUID: controlChar = c
            case backfillUUID: backfillChar = c
            default: break
            }
        }
        guard let authChar = authChar, let backfill = backfillChar else { log("G7 characteristics missing"); return }
        status("Authenticating…")
        // The G7 pairing exchange runs over the auth (3535) and backfill (3538)
        // characteristics as indications.
        peripheral.setNotifyValue(true, for: authChar)
        peripheral.setNotifyValue(true, for: backfill)
        auth = G7Authenticator(pairingCode: pairingCode, log: { [weak self] in self?.log($0) })
        if let first = auth?.start() {
            peripheral.writeValue(first, for: authChar, type: .withResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }

        if characteristic.uuid == authenticationUUID || characteristic.uuid == backfillUUID {
            guard let result = auth?.handle(data, from: characteristic.uuid) else { return }
            switch result {
            case .send(let bytes, let toAuth):
                let target = toAuth ? authChar : backfillChar
                if let t = target { peripheral.writeValue(bytes, for: t, type: .withResponse) }
            case .bond:
                log("Requesting bond (expect an iOS pairing prompt)")
            case .signedOn:
                log("Signed on"); requestGlucose()
            case .failed(let why):
                status("G7 sign-on failed"); log("Sign-on failed: \(why)")
            case .wait:
                break
            }
            return
        }

        if characteristic.uuid == controlUUID { parseGlucose(data) }
    }
}
