import Foundation
import CoreBluetooth
import CommonCrypto

/// Native direct Bluetooth connection to a Dexcom G6 transmitter. No Nightscout,
/// no internet: the phone talks straight to the transmitter over Bluetooth LE,
/// so readings keep coming with wifi and cellular off.
///
/// This follows the well-established G5/G6 transmitter protocol (the same one
/// xDrip and Loop use): scan for the transmitter by the last two characters of
/// its serial, authenticate with an AES challenge keyed on the serial, bond,
/// then request the current glucose record every time the transmitter wakes
/// (about every 5 minutes).
///
/// Bluetooth can't be tested off-device, so this is the first on-device
/// iteration. Every step writes to the log you can read on the Transmitter
/// screen, which is how we tune the handshake together.
final class DexcomG6Source: NSObject, GlucoseSource {

    let displayName = "Dexcom G6"
    var onStatus: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private let transmitterID: String
    private weak var store: GlucoseStore?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?

    private var authChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?
    private var backfillChar: CBCharacteristic?

    private var singleUseToken = Data()
    private var previous: GlucoseReading?
    private var pendingStart = false
    private var stopSent = false
    private var pendingCode = ""

    /// Real session start reported by the transmitter, nil when none is running.
    var onSession: ((Date?) -> Void)?

    // Dexcom CGM service and its characteristics (CGMBLEKit UUIDs).
    private let advertServiceUUID = CBUUID(string: "FEBC")
    private let cgmServiceUUID     = CBUUID(string: "F8083532-849E-531C-C594-30F1F86A4EA5")
    private let communicationUUID  = CBUUID(string: "F8083533-849E-531C-C594-30F1F86A4EA5")
    private let controlUUID        = CBUUID(string: "F8083534-849E-531C-C594-30F1F86A4EA5")
    private let authenticationUUID = CBUUID(string: "F8083535-849E-531C-C594-30F1F86A4EA5")
    private let backfillUUID       = CBUUID(string: "F8083536-849E-531C-C594-30F1F86A4EA5")

    // The transmitter advertises as "Dexcom" + the last two characters of the serial.
    private var expectedName: String {
        let s = transmitterID.uppercased()
        return "Dexcom" + (s.count >= 2 ? String(s.suffix(2)) : s)
    }

    init(transmitterID: String) {
        self.transmitterID = transmitterID.uppercased()
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        log("Starting Bluetooth, looking for \(expectedName)")
        // Restore identifier lets iOS relaunch us for the transmitter in the background.
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "gluco.g6.central"])
    }

    func stop() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        central?.stopScan()
        peripheral = nil
        central = nil
    }

    // MARK: - helpers

    private func status(_ s: String) { DispatchQueue.main.async { self.onStatus?(s) } }

    private func log(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async { self.onLog?("\(t)  \(s)") }
    }

    private func beginScan() {
        guard central?.state == .poweredOn else { return }
        status("Scanning…")
        log("Scanning for the transmitter")
        central?.scanForPeripherals(withServices: [advertServiceUUID], options: nil)
    }

    // MARK: - reading

    private func publish(glucose: Int, trendByte: Int8) {
        let now = Date()
        // Derive the arrow from the slope between readings; the transmitter's own
        // trend byte is kept for later once we confirm its scaling on-device.
        var dir: TrendDirection = .flat
        if let prev = previous {
            let mins = now.timeIntervalSince(prev.date) / 60.0
            if mins > 0.5 {
                let rate = Double(glucose - prev.value) / mins
                switch rate {
                case 3...:       dir = .doubleUp
                case 2..<3:      dir = .singleUp
                case 1..<2:      dir = .fortyFiveUp
                case -1...1:     dir = .flat
                case -2 ..< -1:  dir = .fortyFiveDown
                case -3 ..< -2:  dir = .singleDown
                default:         dir = .doubleDown
                }
            }
        }
        let r = GlucoseReading(value: glucose, date: now, trend: dir)
        previous = r
        DispatchQueue.main.async {
            self.store?.add(r)
            self.status("Connected to \(self.displayName)")
        }
        log("Reading \(glucose) mg/dL (trend byte \(trendByte))")
    }
}

// MARK: - CBCentralManagerDelegate

extension DexcomG6Source: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            log("Bluetooth on")
            beginScan()
        case .poweredOff:
            status("Turn Bluetooth on")
            log("Bluetooth off")
        case .unauthorized:
            status("Allow Bluetooth for Gluco in Settings")
            log("Bluetooth not allowed")
        default:
            log("Bluetooth state: \(central.state.rawValue)")
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = ps.first {
            peripheral = p
            p.delegate = self
            log("Restored transmitter connection")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        // Match the specific transmitter when we can; otherwise take the Dexcom device.
        let isMine = name.caseInsensitiveCompare(expectedName) == .orderedSame
        guard isMine || name.lowercased().hasPrefix("dexcom") else { return }
        log("Found \(name)")
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        status("Connecting…")
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected, finding services")
        peripheral.discoverServices([cgmServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        log("Disconnected\(error != nil ? ": \(error!.localizedDescription)" : "")")
        authChar = nil; controlChar = nil
        // The transmitter sleeps between readings; scan again for the next wake.
        beginScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        log("Connect failed\(error != nil ? ": \(error!.localizedDescription)" : "")")
        beginScan()
    }
}

// MARK: - CBPeripheralDelegate

extension DexcomG6Source: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == cgmServiceUUID }) else {
            log("CGM service not found"); return
        }
        peripheral.discoverCharacteristics(
            [communicationUUID, controlUUID, authenticationUUID, backfillUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case authenticationUUID: authChar = c
            case controlUUID:        controlChar = c
            case backfillUUID:       backfillChar = c
            default: break
            }
        }
        guard let auth = authChar else { log("Auth characteristic missing"); return }
        // Begin the authentication handshake.
        status("Authenticating…")
        peripheral.setNotifyValue(true, for: auth)
        singleUseToken = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        var msg = Data([0x01]); msg.append(singleUseToken); msg.append(0x02)  // AuthRequest
        log("Sending auth request")
        peripheral.writeValue(msg, for: auth, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error { log("Notify error: \(e.localizedDescription)") }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value, let opcode = data.first else { return }

        if characteristic.uuid == authenticationUUID {
            switch opcode {
            case 0x03:   // AuthChallenge: [0x03] token hash(8) + challenge(8)
                guard data.count >= 17 else { log("Short auth challenge"); return }
                let challenge = data.subdata(in: 9..<17)
                guard let key = aesKey(), let hash = aesECB(challenge + challenge, key: key) else {
                    log("Could not build challenge response"); return
                }
                var reply = Data([0x04]); reply.append(hash.prefix(8))   // AuthChallengeTx
                log("Answering challenge")
                peripheral.writeValue(reply, for: characteristic, type: .withResponse)

            case 0x05:   // AuthStatus: [0x05] authenticated(1) bonded(1)
                let authed = data.count > 1 ? data[1] : 0
                let bonded = data.count > 2 ? data[2] : 0
                log("Auth status: authenticated=\(authed) bonded=\(bonded)")
                // The G6 reports success as a nonzero value (commonly 2);
                // only 0 is a real rejection.
                if authed == 0 {
                    status("Authentication rejected")
                    log("Authentication rejected by the transmitter. Check the serial.")
                    return
                }
                if bonded != 1 {
                    log("Requesting bond (expect an iOS pairing prompt)")
                    peripheral.writeValue(Data([0x06, 0x19]), for: characteristic, type: .withResponse) // KeepAlive 25s
                    peripheral.writeValue(Data([0x07]), for: characteristic, type: .withResponse)       // BondRequest
                }
                if pendingStart { requestTransmitterTime() } else { requestGlucose() }

            default:
                log("Auth opcode \(opcode)")
            }
            return
        }

        if characteristic.uuid == controlUUID {
            switch opcode {
            case 0x4f, 0x31:   // glucose response (G6 / older), same layout
                parseGlucose(data)
            case 0x25:         // TransmitterTimeRx: [25][status][currentTime:4][sessionStart:4][crc:2]
                guard data.count >= 6 else { log("Short transmitter time"); return }
                let dexNow = UInt32(data[2]) | (UInt32(data[3]) << 8) | (UInt32(data[4]) << 16) | (UInt32(data[5]) << 24)
                guard data.count >= 10 else { log("Short transmitter time"); return }
                let started = UInt32(data[6]) | (UInt32(data[7]) << 8) | (UInt32(data[8]) << 16) | (UInt32(data[9]) << 24)
                let active = started != UInt32.max && started <= dexNow
                if pendingStart {
                    // A running session has to end before a new one is accepted.
                    if active && !stopSent { sendSessionStop(dexNow: dexNow) }
                    else { sendSessionStart(dexNow: dexNow) }
                } else {
                    let date: Date? = active ? Date().addingTimeInterval(-Double(dexNow - started)) : nil
                    log(active ? "Session age \((dexNow - started) / 3600) hours" : "No sensor session running")
                    DispatchQueue.main.async { self.onSession?(date) }
                }
            case 0x29:         // SessionStopRx: [29][status][received]...
                log("Session stop response: status=\(data.count > 1 ? data[1] : 255) received=\(data.count > 2 ? data[2] : 255)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    guard let self = self, self.pendingStart else { return }
                    self.requestTransmitterTime()
                }
            case 0x27:         // SessionStartRx: [27][status][received][reqStart:4][sessionStart:4][txTime:4][crc:2]
                let st = data.count > 1 ? data[1] : 255
                let received = data.count > 2 ? data[2] : 255
                log("Session start response: status=\(st) received=\(received)")
                pendingStart = false
                // 1, 5 and 6 are all accepted (5 and 6 are the G6 forms).
                if st == 0 && [1, 5, 6].contains(received) {
                    status("Sensor started, warming up")
                    log("Sensor session started. Warmup is about 2 hours.")
                } else {
                    let why = received == 2 ? "a session is already running"
                            : received == 3 ? "invalid request"
                            : received == 4 ? "transmitter clock error" : "code \(received)"
                    status("Start not accepted: \(why)")
                    log("Transmitter did not accept the start: \(why)")
                }
                requestGlucose()
            default:
                log("Control opcode \(opcode)")
            }
        }
    }

    private func requestGlucose() {
        guard let control = controlChar else { return }
        peripheral?.setNotifyValue(true, for: control)
        var msg = Data([0x4e])            // GlucoseG6Tx
        appendCRC(&msg)
        log("Requesting glucose")
        peripheral?.writeValue(msg, for: control, type: .withResponse)
    }

    /// Ask the app to start a brand new sensor session on this transmitter. The
    /// start runs on the next connect+auth cycle, so we drop the current link to
    /// bring one around immediately.
    func beginNewSession(code: String) {
        guard G6SensorCode.isValid(code) else { status("That sensor code isn't a valid G6 code"); return }
        pendingStart = true
        stopSent = false
        pendingCode = code
        log("Start new sensor requested")
        status("Starting new sensor…")
        if let p = peripheral { central?.cancelPeripheralConnection(p) } else { beginScan() }
    }

    private func requestTransmitterTime() {
        guard let control = controlChar else { return }
        peripheral?.setNotifyValue(true, for: control)
        var msg = Data([0x24])            // TransmitterTimeTx
        appendCRC(&msg)
        log("Requesting transmitter time")
        peripheral?.writeValue(msg, for: control, type: .withResponse)
    }

    private func sendSessionStop(dexNow: UInt32) {
        guard let control = controlChar else { return }
        stopSent = true
        var msg = Data([0x28])            // SessionStopTx
        appendUInt32(&msg, dexNow)
        appendCRC(&msg)
        log("Ending the old session first")
        peripheral?.writeValue(msg, for: control, type: .withResponse)
    }

    private func sendSessionStart(dexNow: UInt32) {
        guard let control = controlChar,
              let (a, b) = G6SensorCode.parameters(for: pendingCode) else { return }
        let unix = UInt32(Date().timeIntervalSince1970)
        var msg = Data([0x26])            // SessionStartTx
        appendUInt32(&msg, dexNow)        // startTime: now, in transmitter clock
        appendUInt32(&msg, unix)          // secondsSince1970
        for v in [a, b, UInt16(0)] {      // calibration values from the sensor code
            msg.append(UInt8(v & 0xFF)); msg.append(UInt8(v >> 8))
        }
        appendCRC(&msg)
        log("Starting sensor session (startTime=\(dexNow))")
        peripheral?.writeValue(msg, for: control, type: .withResponse)
    }

    private func appendUInt32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8((v >> 24) & 0xFF))
    }

    private func parseGlucose(_ data: Data) {
        // [opcode][status][sequence:4][timestamp:4][glucose:2][state][trend]
        guard data.count >= 14 else { log("Short glucose message (\(data.count))"); return }
        let raw = UInt16(data[10]) | (UInt16(data[11]) << 8)
        let value = Int(raw & 0x0FFF)
        let trend = Int8(bitPattern: data[13])
        // Only these states carry a usable glucose. During warmup, after a
        // stop or on a failure the number must not reach the screen or alerts.
        let state = data[12]
        if [0x06, 0x07, 0x0e].contains(state) {
            publish(glucose: value, trendByte: trend)
        } else {
            log("No usable glucose, sensor state \(state)")
            switch state {
            case 0x01: status("No sensor session running")
            case 0x02: status("Sensor warming up")
            case 0x04, 0x05: status("Sensor needs a fingerstick calibration")
            case 0x0b, 0x0c, 0x0f, 0x10, 0x11: status("Sensor failed or session ended")
            default: status("Sensor has no reading right now")
            }
        }
        // Then ask when this session started, for Insertion Time.
        if !pendingStart { requestTransmitterTime() }
    }
}

// MARK: - crypto + crc

private extension DexcomG6Source {
    /// AES-128 key: "00" + serial + "00" + serial, as ASCII (16 bytes for a 6-char serial).
    func aesKey() -> Data? {
        let s = "00" + transmitterID + "00" + transmitterID
        let d = Data(s.utf8)
        return d.count == 16 ? d : nil
    }

    func aesECB(_ input: Data, key: Data) -> Data? {
        var out = Data(count: input.count + kCCBlockSizeAES128)
        let outCount = out.count
        let keyCount = key.count
        let inCount = input.count
        var moved = 0
        let status = out.withUnsafeMutableBytes { o in
            input.withUnsafeBytes { i in
                key.withUnsafeBytes { k in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode),
                            k.baseAddress, keyCount, nil,
                            i.baseAddress, inCount,
                            o.baseAddress, outCount, &moved)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return out.prefix(moved)
    }

    /// CRC-16/XMODEM over the message, appended little-endian (tuning point on-device).
    func appendCRC(_ msg: inout Data) {
        var crc: UInt16 = 0x0000
        for b in msg {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1)
            }
        }
        msg.append(UInt8(crc & 0xFF))
        msg.append(UInt8((crc >> 8) & 0xFF))
    }
}
