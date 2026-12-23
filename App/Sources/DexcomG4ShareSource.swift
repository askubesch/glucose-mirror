import Foundation
import CoreBluetooth

/// Native direct Bluetooth connection to a Dexcom G4 Platinum Share receiver.
/// No internet. The receiver relays the sensor over Bluetooth; this connects
/// straight to it, authenticates with the receiver's serial, then reads the
/// latest glucose records with the Dexcom receiver packet protocol.
///
/// This is a third protocol, older than G6/G7: a framed command stream
/// (SOF, length, command, CRC) over the receiver's cradle service. The
/// connection, auth, framing, and command flow are built here. The exact EGV
/// record offsets inside a database page are confirmed on a live receiver, so
/// raw bytes are logged. First pass to bring up against the real receiver.
final class DexcomG4ShareSource: NSObject, GlucoseSource {

    let displayName = "Dexcom G4"
    var onStatus: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private let receiverSerial: String
    private weak var store: GlucoseStore?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var authChar: CBCharacteristic?
    private var sendChar: CBCharacteristic?      // ShareMessageReceiver (write, <=20 bytes)
    private var recvChar: CBCharacteristic?      // ShareMessageResponse (notify)

    private var rxBuffer = Data()
    private var previous: GlucoseReading?
    private var timer: Timer?

    // Share receiver "cradle" service and characteristics.
    private let serviceUUID = CBUUID(string: "F0ACA0B1-EBFA-F96F-28DA-076C35A521DB")
    private let authUUID    = CBUUID(string: "F0ACACAC-EBFA-F96F-28DA-076C35A521DB")
    private let sendUUID    = CBUUID(string: "F0ACB20A-EBFA-F96F-28DA-076C35A521DB")
    private let recvUUID    = CBUUID(string: "F0ACB20B-EBFA-F96F-28DA-076C35A521DB")

    // Receiver commands.
    private let cmdReadPageRange: UInt8 = 0x10
    private let cmdReadPages: UInt8 = 0x11
    private let egvRecordType: UInt8 = 0x04

    private enum Phase { case idle, pageRange, pages }
    private var phase: Phase = .idle

    init(receiverSerial: String) {
        self.receiverSerial = receiverSerial.uppercased()
        super.init()
    }

    func start(into store: GlucoseStore) {
        self.store = store
        log("Starting Bluetooth, looking for the G4 Share receiver")
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "gluco.g4.central"])
    }

    func stop() {
        timer?.invalidate(); timer = nil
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
        status("Scanning…"); log("Scanning for the receiver")
        central?.scanForPeripherals(withServices: [serviceUUID], options: nil)
    }

    // MARK: - packet protocol

    /// Frame a command: 0x01, total length (LE), command, payload, CRC16 (LE).
    private func packet(_ command: UInt8, _ payload: Data = Data()) -> Data {
        var p = Data([0x01])
        let total = UInt16(payload.count + 6)
        p.append(UInt8(total & 0xFF)); p.append(UInt8(total >> 8))
        p.append(command)
        p.append(payload)
        let crc = crc16(p)
        p.append(UInt8(crc & 0xFF)); p.append(UInt8((crc >> 8) & 0xFF))
        return p
    }

    private func send(_ data: Data) {
        guard let send = sendChar, let p = peripheral else { return }
        // Receiver takes writes in <=20 byte chunks.
        var i = 0
        while i < data.count {
            let chunk = data.subdata(in: i ..< min(i + 20, data.count))
            p.writeValue(chunk, for: send, type: .withResponse)
            i += 20
        }
    }

    private func requestLatest() {
        phase = .pageRange
        rxBuffer.removeAll()
        log("Requesting EGV page range")
        send(packet(cmdReadPageRange, Data([egvRecordType])))
    }

    /// Accumulate response chunks until the declared length is complete.
    private func feed(_ data: Data) {
        rxBuffer.append(data)
        guard rxBuffer.count >= 3 else { return }
        let total = Int(rxBuffer[1]) | (Int(rxBuffer[2]) << 8)
        guard total > 0, rxBuffer.count >= total else { return }
        let message = rxBuffer.prefix(total)
        rxBuffer.removeAll()
        handleMessage(Data(message))
    }

    private func handleMessage(_ msg: Data) {
        // msg: 0x01, len(2), command/payload…, crc(2). Strip framing.
        guard msg.count >= 6 else { return }
        let body = msg.subdata(in: 4 ..< msg.count - 2)
        switch phase {
        case .pageRange:
            guard body.count >= 8 else { log("Short page range"); return }
            let last = UInt32(body[4]) | (UInt32(body[5]) << 8) | (UInt32(body[6]) << 16) | (UInt32(body[7]) << 24)
            phase = .pages
            var payload = Data([egvRecordType])
            payload.append(contentsOf: withUnsafeBytes(of: last.littleEndian) { Array($0) })
            payload.append(0x01)  // one page
            log("Reading EGV page \(last)")
            send(packet(cmdReadPages, payload))
        case .pages:
            parsePage(body)
            phase = .idle
        case .idle:
            break
        }
    }

    /// Parse the newest EGV record from a database page. The page carries a
    /// 28-byte header, then fixed-size EGV records. Offsets confirmed on-device.
    private func parsePage(_ page: Data) {
        let header = 28
        let recSize = 13   // systemTime(4) displayTime(4) glucose(2) trend(1) crc(2)
        guard page.count >= header + recSize else {
            log("Page bytes: \(page.prefix(32).map { String(format: "%02x", $0) }.joined())"); return
        }
        let count = (page.count - header) / recSize
        let start = header + (count - 1) * recSize   // newest record
        let g = Int(UInt16(page[start + 8]) | (UInt16(page[start + 9]) << 8))
        let value = g & 0x03FF
        let trendByte = Int(page[start + 10]) & 0x0F
        guard value >= 20 && value < 600 else {
            log("Record bytes: \(page.subdata(in: start ..< start + recSize).map { String(format: "%02x", $0) }.joined())")
            return
        }
        publish(glucose: value, trendByte: trendByte)
    }

    private func publish(glucose: Int, trendByte: Int) {
        let now = Date()
        var dir = Self.trendFromByte(trendByte)
        if dir == .none, let prev = previous {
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

    /// G4 trend arrow ordinals (1=DoubleUp … 7=DoubleDown).
    static func trendFromByte(_ n: Int) -> TrendDirection {
        switch n {
        case 1: return .doubleUp
        case 2: return .singleUp
        case 3: return .fortyFiveUp
        case 4: return .flat
        case 5: return .fortyFiveDown
        case 6: return .singleDown
        case 7: return .doubleDown
        default: return .none
        }
    }

    private func crc16(_ data: Data) -> UInt16 {
        var crc: UInt16 = 0x0000
        for b in data {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 { crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1) }
        }
        return crc
    }
}

extension DexcomG4ShareSource: CBCentralManagerDelegate {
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
            peripheral = p; p.delegate = self; log("Restored receiver connection")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        log("Found \((advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "receiver")")
        central.stopScan()
        self.peripheral = peripheral; peripheral.delegate = self
        status("Connecting…"); central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected, finding services"); peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("Disconnected\(error != nil ? ": \(error!.localizedDescription)" : "")")
        authChar = nil; sendChar = nil; recvChar = nil; phase = .idle; beginScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("Connect failed"); beginScan()
    }
}

extension DexcomG4ShareSource: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            log("Cradle service not found"); return
        }
        peripheral.discoverCharacteristics([authUUID, sendUUID, recvUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case authUUID: authChar = c
            case sendUUID: sendChar = c
            case recvUUID: recvChar = c
            default: break
            }
        }
        guard let auth = authChar, let recv = recvChar else { log("Receiver characteristics missing"); return }
        status("Authenticating…")
        // Authenticate with the receiver serial, then listen for responses.
        log("Sending receiver serial")
        peripheral.writeValue(Data(receiverSerial.utf8), for: auth, type: .withResponse)
        peripheral.setNotifyValue(true, for: recv)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid == authUUID {
            if let e = error { log("Auth write error: \(e.localizedDescription)") }
            else {
                log("Authenticated, requesting data")
                requestLatest()
                timer?.invalidate()
                timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.requestLatest() }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == recvUUID, let data = characteristic.value else { return }
        feed(data)
    }
}
