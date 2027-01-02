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
    /// Setup progress for the screen.
    var onLink: ((SensorLink) -> Void)?
    var onSessionState: ((SensorSession) -> Void)?
    var onStartResult: ((String?) -> Void)?   // nil means accepted
    var onCalibration: ((CalibrationState) -> Void)?
    var onLastCalibrated: ((Date?) -> Void)?
    /// Saved to the phone until the transmitter answers, so closing Gluco or a
    /// missed wake never loses a fingerstick.
    private var pendingCal: (value: Int, taken: Date)? {
        didSet {
            let d = UserDefaults.standard
            if let c = pendingCal { d.set(["value": c.value, "taken": c.taken] as [String: Any], forKey: calKey) }
            else { d.removeObject(forKey: calKey) }
        }
    }
    private var calKey: String { "pendingCalibration.g6." + transmitterID }
    private var dexNowSeen: UInt32 = 0
    private var sessionStartSeen: UInt32 = .max
    private func calibration(_ c: CalibrationState) { DispatchQueue.main.async { self.onCalibration?(c) } }

    private var isPaired = false
    private var hold = false     // an error or the Pair prompt stays up until it's resolved
    private func link(_ l: SensorLink) { DispatchQueue.main.async { self.onLink?(l) } }
    private func session(_ s: SensorSession) {
        if pendingStart && s != .starting { return }
        DispatchQueue.main.async { self.onSessionState?(s) }
    }

    /// The transmitter sleeps between readings. Once it has paired, looking for
    /// its next wake is normal and must not show as starting over.
    private func progress(_ l: SensorLink, _ text: String) {
        guard !isPaired && !hold else { return }
        status(text); link(l)
    }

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

    /// Listening: the official Dexcom app on this iPhone runs the transmitter and
    /// Gluco only overhears its answers, the way CGMBLEKit's passive mode does.
    /// Nothing is ever written to the transmitter in this mode, see send().
    private let listenOnly: Bool
    /// Listening, and the transmitter woke without Gluco hearing a reading.
    var onMissed: (() -> Void)?
    private var clockZero: Date?          // when the transmitter's clock read 0
    private var backfillFrames: [Data] = []
    private var backfillHeader: Data?
    private var lastBackfillAsk = Date.distantPast
    private var lastHeard: Date?
    private var heardThisWake = false
    private var quietWakes = 0

    /// Every write to the transmitter goes through here, so listening can't send.
    private func send(_ data: Data, for c: CBCharacteristic, type: CBCharacteristicWriteType) {
        guard !listenOnly else { return }
        peripheral?.writeValue(data, for: c, type: type)
    }

    init(transmitterID: String, listenOnly: Bool) {
        self.transmitterID = transmitterID.uppercased()
        self.listenOnly = listenOnly
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        if !listenOnly, let c = UserDefaults.standard.dictionary(forKey: calKey),
           let v = c["value"] as? Int, let t = c["taken"] as? Date {
            pendingCal = (v, t)
            calibration(.waiting(v, t))
        }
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
        progress(.searching, "Looking for the transmitter…")
        log("Scanning for the transmitter")
        central?.scanForPeripherals(withServices: [advertServiceUUID], options: nil)
        // Once we know the transmitter, also leave a standing connect request.
        // iOS holds it at almost no battery cost and wakes Gluco when the
        // transmitter wakes, where background scanning alone can miss it.
        if listenOnly && peripheral == nil {
            // The Dexcom app may be holding it already, and then it doesn't advertise.
            let held = central?.retrieveConnectedPeripherals(withServices: [cgmServiceUUID, advertServiceUUID]) ?? []
            if let p = held.first(where: { ($0.name ?? "").caseInsensitiveCompare(expectedName) == .orderedSame }) {
                p.delegate = self
                peripheral = p
            }
        }
        if let p = peripheral { central?.connect(p, options: nil) }
    }

    // MARK: - reading

    private func publish(glucose: Int, trendByte: Int8) {
        let now = Date()
        // Overhearing can catch the same answer twice.
        if listenOnly, let prev = previous, now.timeIntervalSince(prev.date) < 60 { return }
        // Fallback arrow from the slope between readings, used only when the
        // transmitter doesn't give its own trend.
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
        if let own = Self.arrow(trendByte) { dir = own }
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
            isPaired = false
            status("Turn Bluetooth on"); link(.failed("Bluetooth is off. Turn it on in Control Center."))
            log("Bluetooth off")
        case .unauthorized:
            status("Allow Bluetooth for Gluco in Settings")
            link(.failed("Gluco isn't allowed to use Bluetooth. Turn it on in the iPhone Settings app under Gluco."))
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
        // Only this serial's transmitter. Another one nearby would just reject us.
        let isMine = name.caseInsensitiveCompare(expectedName) == .orderedSame
        guard isMine else {
            if name.lowercased().hasPrefix("dexcom") {
                log("Saw \(name), waiting for \(expectedName)")
                progress(.otherFound(name), "Found \(name), not \(expectedName)")
            }
            return
        }
        log("Found \(name)")
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        progress(.connecting, "Connecting…")
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        central.stopScan()
        log("Connected, finding services")
        peripheral.discoverServices([cgmServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        log("Disconnected\(error != nil ? ": \(error!.localizedDescription)" : "")")
        authChar = nil; controlChar = nil
        if let e = error as? CBError, e.code == .peerRemovedPairingInformation {
            isPaired = false; hold = true
            link(.failed("The iPhone is holding an old pairing. In the iPhone Settings app, open Bluetooth, tap the i next to \(expectedName), and choose Forget This Device."))
        }
        if listenOnly {
            quietWakes = heardThisWake ? 0 : quietWakes + 1
            let recent = lastHeard.map { Date().timeIntervalSince($0) < 12 * 60 } ?? false
            let justHeard = lastHeard.map { Date().timeIntervalSince($0) < 4 * 60 } ?? false
            if !heardThisWake && !justHeard { onMissed?() }
            if quietWakes >= 3 && !recent {
                isPaired = false; hold = true
                status("Hearing nothing from the Dexcom app")
                link(.failed("Gluco can reach the transmitter but hears no readings. Open the Dexcom G6 app and check that it's getting them."))
            }
        }
        // The transmitter sleeps between readings. Give it 2 seconds to shut
        // down, then wait for its next wake.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.beginScan() }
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
        if listenOnly {
            heardThisWake = false
            progress(.connecting, "Listening for the Dexcom app…")
            log("Listening")
            peripheral.setNotifyValue(true, for: auth)
            return
        }
        // Begin the authentication handshake.
        progress(.connecting, "Authenticating…")
        peripheral.setNotifyValue(true, for: auth)
        singleUseToken = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        var msg = Data([0x01]); msg.append(singleUseToken); msg.append(0x02)  // AuthRequest
        log("Sending auth request")
        send(msg, for: auth, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error { log("Notify error: \(e.localizedDescription)"); notePairingError(e) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error { log("Write error: \(e.localizedDescription)"); notePairingError(e) }
    }

    /// The transmitter refuses control messages until iOS has paired with it.
    private func notePairingError(_ e: Error) {
        guard let att = e as? CBATTError,
              att.code == .insufficientAuthentication || att.code == .insufficientEncryption else { return }
        isPaired = false; hold = true
        if listenOnly {
            link(.failed("This iPhone isn't paired with the transmitter yet. Pair it in the Dexcom G6 app first."))
            return
        }
        status("Waiting for you to tap Pair"); link(.pairing)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value, let opcode = data.first else { return }

        if characteristic.uuid == backfillUUID {
            // Frames count up from 1. The second byte names the batch.
            guard data.count > 2 else { return }
            if data[0] == 1 { backfillFrames = [data] }
            else if let first = backfillFrames.first, Int(data[0]) == backfillFrames.count + 1, data[1] == first[1] {
                backfillFrames.append(data)
            }
            readBackfill()
            return
        }

        if listenOnly && characteristic.uuid == authenticationUUID {
            // Once the Dexcom app has signed in, its answers can be overheard.
            if opcode == 0x05, data.count > 2, data[1] != 0, data[2] == 1, let control = controlChar {
                log("The Dexcom app signed in, listening for readings")
                peripheral.setNotifyValue(true, for: control)
            }
            return
        }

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
                send(reply, for: characteristic, type: .withResponse)

            case 0x05:   // AuthStatus: [0x05] authenticated(1) bonded(1)
                let authed = data.count > 1 ? data[1] : 0
                let bonded = data.count > 2 ? data[2] : 0
                log("Auth status: authenticated=\(authed) bonded=\(bonded)")
                // The G6 reports success as a nonzero value (commonly 2);
                // only 0 is a real rejection.
                if authed == 0 {
                    isPaired = false; hold = true
                    status("Authentication rejected")
                    link(.failed("The transmitter rejected this serial. Tap Cancel and check all 6 characters."))
                    log("Authentication rejected by the transmitter. Check the serial.")
                    return
                }
                if bonded != 1 {
                    isPaired = false; hold = true
                    status("Waiting for you to tap Pair"); link(.pairing)
                    log("Requesting bond (expect an iOS pairing prompt)")
                    send(Data([0x06, 0x19]), for: characteristic, type: .withResponse) // KeepAlive 25s
                    send(Data([0x07]), for: characteristic, type: .withResponse)       // BondRequest
                }
                if pendingStart { requestTransmitterTime() } else { requestGlucose() }

            default:
                log("Auth opcode \(opcode)")
            }
            return
        }

        if characteristic.uuid == controlUUID {
            // A control reply only arrives over a paired link, so this confirms it.
            if listenOnly {
                heardThisWake = true; quietWakes = 0; lastHeard = Date()
                // Starts, stops and calibrations here are the Dexcom app's own.
                if [0x27, 0x29, 0x35].contains(opcode) { return }
            }
            isPaired = true; hold = false
            link(.paired)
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
                    if !active { session(.none) }
                    dexNowSeen = dexNow; sessionStartSeen = active ? started : .max
                    clockZero = Date().addingTimeInterval(-Double(dexNow))
                    readBackfill()
                    if pendingCal != nil { sendCalibration(dexNow: dexNow, active: active) }
                    else { requestLastCalibration() }
                }
            case 0x35:         // CalibrateRx: [35][info][result][crc:2]
                let result = data.count > 2 ? data[2] : 255
                log("Calibration response: \(result)")
                let value = pendingCal?.value ?? 0
                // Not ready yet: keep it and try again at the next wake.
                if result != 0x0e { pendingCal = nil }
                switch result {
                case 0x00, 0x06, 0x0d: calibration(.accepted(value, needsSecond: result == 0x06))
                case 0x08: calibration(.failed("The transmitter received \(value) and rejected it. Its readings were not changed."))
                case 0x0b: calibration(.failed("The sensor is stopped, so it can't be calibrated."))
                case 0x0e:
                    if let c = pendingCal { calibration(.waiting(c.value, c.taken)) }
                default:   calibration(.failed("The transmitter answered with code \(result)."))
                }
                requestLastCalibration()
            case 0x33:         // CalibrationDataRx: glucose at 11, transmitter time at 13
                guard data.count >= 19 else { log("Short calibration data"); return }
                let when = UInt32(data[13]) | (UInt32(data[14]) << 8) | (UInt32(data[15]) << 16) | (UInt32(data[16]) << 24)
                // Only one made during this sensor's session counts.
                let real = sessionStartSeen != .max && when >= sessionStartSeen && when <= dexNowSeen
                let date: Date? = real ? Date().addingTimeInterval(-Double(dexNowSeen - when)) : nil
                DispatchQueue.main.async { self.onLastCalibrated?(date) }
                requestBackfill()
            case 0x51:         // GlucoseBackfillRx: [51][status][state][id][from:4][to:4][length:4][crc:2][crc:2]
                backfillHeader = data
                readBackfill()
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
                    session(.warmup)
                    DispatchQueue.main.async { self.onSession?(Date()); self.onStartResult?(nil) }
                    log("Sensor session started. Warmup is about 2 hours.")
                } else {
                    let why = received == 2 ? "a session is already running"
                            : received == 3 ? "invalid request"
                            : received == 4 ? "transmitter clock error" : "code \(received)"
                    status("Start not accepted: \(why)")
                    DispatchQueue.main.async { self.onStartResult?("The transmitter answered: \(why).") }
                    log("Transmitter did not accept the start: \(why)")
                }
                requestGlucose()
            default:
                log("Control opcode \(opcode)")
            }
        }
    }

    private func requestGlucose() {
        guard !listenOnly, let control = controlChar else { return }
        peripheral?.setNotifyValue(true, for: control)
        var msg = Data([0x4e])            // GlucoseG6Tx
        appendCRC(&msg)
        log("Requesting glucose")
        send(msg, for: control, type: .withResponse)
    }

    /// Ask the app to start a brand new sensor session on this transmitter. The
    /// start runs on the next connect+auth cycle, so we drop the current link to
    /// bring one around immediately.
    func beginNewSession(code: String) {
        guard !listenOnly else { return }
        guard G6SensorCode.isValid(code) else { status("That sensor code isn't a valid G6 code"); return }
        pendingStart = true
        stopSent = false
        pendingCode = code
        // A fingerstick meant for the old sensor must not reach the new one.
        if pendingCal != nil { pendingCal = nil; calibration(.idle) }
        log("Start new sensor requested")
        status("Starting new sensor…")
        session(.starting)
        if let p = peripheral, p.state == .connected { central?.cancelPeripheralConnection(p) }
        else { beginScan() }
    }

    /// Queue a fingerstick. It goes out the next time the transmitter wakes.
    func calibrate(_ value: Int) {
        guard !listenOnly, (40...400).contains(value) else { return }
        let now = Date()
        pendingCal = (value, now)
        calibration(.waiting(value, now))
        log("Calibration \(value) waiting for the transmitter")
    }

    private func sendCalibration(dexNow: UInt32, active: Bool) {
        guard let control = controlChar, let cal = pendingCal else { return }
        let age = Date().timeIntervalSince(cal.taken)
        // The message carries the time of the fingerstick, so a late one is
        // matched to when it was taken. One hour is the limit xDrip uses.
        guard age < 60 * 60 else {
            pendingCal = nil
            calibration(.failed("The \(cal.value) fingerstick couldn't reach the transmitter within an hour, so it was not sent. The transmitter's readings were not changed."))
            return
        }
        guard active else { return }      // keep it until a sensor is running
        var msg = Data([0x34])            // CalibrateGlucoseTx
        msg.append(UInt8(cal.value & 0xFF)); msg.append(UInt8(cal.value >> 8))
        appendUInt32(&msg, dexNow - UInt32(max(0, age)))   // when the fingerstick was taken
        appendCRC(&msg)
        log("Sending calibration \(cal.value)")
        send(msg, for: control, type: .withResponse)
    }

    private func requestLastCalibration() {
        guard !listenOnly, let control = controlChar else { return }
        var msg = Data([0x32])            // CalibrationDataTx
        appendCRC(&msg)
        send(msg, for: control, type: .withResponse)
    }

    private func requestTransmitterTime() {
        guard !listenOnly, let control = controlChar else { return }
        peripheral?.setNotifyValue(true, for: control)
        var msg = Data([0x24])            // TransmitterTimeTx
        appendCRC(&msg)
        log("Requesting transmitter time")
        send(msg, for: control, type: .withResponse)
    }

    private func sendSessionStop(dexNow: UInt32) {
        guard let control = controlChar else { return }
        stopSent = true
        var msg = Data([0x28])            // SessionStopTx
        appendUInt32(&msg, dexNow)
        appendCRC(&msg)
        log("Ending the old session first")
        send(msg, for: control, type: .withResponse)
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
        send(msg, for: control, type: .withResponse)
    }

    private func appendUInt32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8((v >> 24) & 0xFF))
    }

    private func u32(_ d: Data, _ i: Int) -> UInt32 {
        UInt32(d[i]) | (UInt32(d[i + 1]) << 8) | (UInt32(d[i + 2]) << 16) | (UInt32(d[i + 3]) << 24)
    }

    /// Ask for readings missed in the last 3 hours. Never when only listening.
    private func requestBackfill() {
        guard !listenOnly, let control = controlChar, let zero = clockZero, sessionStartSeen != .max,
              Date().timeIntervalSince(lastBackfillAsk) > 10 * 60, let gap = store?.gap(hours: 3) else { return }
        let from = max(gap.from.timeIntervalSince(zero) + 60, Double(sessionStartSeen))
        let to = min(gap.to.timeIntervalSince(zero) - 60, Double(dexNowSeen))
        guard from > 0, to - from > 120 else { return }
        lastBackfillAsk = Date()
        backfillFrames = []; backfillHeader = nil
        var msg = Data([0x50, 0x05, 0x02, 0x00])   // GlucoseBackfillTx
        appendUInt32(&msg, UInt32(from)); appendUInt32(&msg, UInt32(to))
        msg.append(Data(count: 6))
        appendCRC(&msg)
        log("Asking for missed readings")
        send(msg, for: control, type: .withResponse)
    }

    /// Put a batch of past readings together once all of it has arrived. Layout
    /// and checks follow CGMBLEKit. Anything that doesn't check out is dropped.
    private func readBackfill() {
        guard let h = backfillHeader, h.count == 20, h[1] == 0, h[2] == 1, let zero = clockZero else { return }
        let joined = backfillFrames.reduce(into: Data()) { $0.append($1) }
        guard !joined.isEmpty, joined.count == Int(u32(h, 12)) else { return }
        let frames = backfillFrames
        backfillHeader = nil; backfillFrames = []
        guard crc16(joined) == UInt16(h[16]) | (UInt16(h[17]) << 8) else { log("Missed readings arrived damaged, skipped"); return }
        let body = [UInt8](frames.reduce(into: Data()) { $0.append($1.dropFirst(2)) }.dropFirst(4))
        var times: [UInt32] = [], out: [GlucoseReading] = []
        for i in stride(from: 0, to: body.count - 7, by: 8) {
            let r = Data(body[i..<(i + 8)])
            let t = u32(r, 0)
            let value = Int((UInt16(r[4]) | (UInt16(r[5]) << 8)) & 0x0FFF)
            times.append(t)
            guard [0x06, 0x07, 0x0e].contains(r[6]), (39...401).contains(value) else { continue }
            out.append(GlucoseReading(value: value, date: zero.addingTimeInterval(Double(t)),
                                      trend: Self.arrow(Int8(bitPattern: r[7])) ?? .none))
        }
        guard times.first == u32(h, 4), times.last == u32(h, 8), times == times.sorted() else {
            log("Missed readings in an unknown format, skipped"); return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let n = self.store?.fill(out, check: false) ?? 0
            self.log("Filled in \(n) missed readings from the transmitter")
        }
    }

    /// The transmitter's own trend, in tenths of mg/dL per minute. 127 is unknown.
    private static func arrow(_ byte: Int8) -> TrendDirection? {
        guard byte != Int8.max && byte != Int8.min else { return nil }
        switch Double(byte) / 10 {
        case 3...:       return .doubleUp
        case 2..<3:      return .singleUp
        case 1..<2:      return .fortyFiveUp
        case -1 ..< 1:   return .flat
        case -2 ..< -1:  return .fortyFiveDown
        case -3 ..< -2:  return .singleDown
        default:         return .doubleDown
        }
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
            session(.running)
        } else {
            log("No usable glucose, sensor state \(state)")
            switch state {
            case 0x01: status("No sensor session running"); session(.none)
            case 0x02: status("Sensor warming up"); session(.warmup)
            case 0x04, 0x05:
                status("Sensor needs a fingerstick calibration")
                session(.needsCalibration)
            case 0x0b, 0x0c, 0x0f, 0x10, 0x11:
                status("Sensor failed or session ended")
                session(.ended("The transmitter says this sensor failed or its session ended (state \(state))."))
            default:
                status("Sensor has no reading right now")
                session(.paused("The sensor is having trouble (state \(state)). This often clears by itself."))
            }
        }
        // Past readings arrive here, whether the Dexcom app or Gluco asked.
        if let b = backfillChar { peripheral?.setNotifyValue(true, for: b) }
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
        let crc = crc16(msg)
        msg.append(UInt8(crc & 0xFF))
        msg.append(UInt8((crc >> 8) & 0xFF))
    }

    func crc16(_ msg: Data) -> UInt16 {
        var crc: UInt16 = 0x0000
        for b in msg {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1)
            }
        }
        return crc
    }
}
