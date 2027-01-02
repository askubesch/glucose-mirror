import CoreBluetooth
import UIKit

/// Uses a Dexcom G6 transmitter purely as an alarm clock for internet sources.
/// It wakes about every 5 minutes, iOS wakes Gluco with it, and Gluco fetches
/// the newest reading. Works beside the official Dexcom app on the same iPhone:
/// it never signs in, never writes, and never subscribes to anything, so the
/// Dexcom app keeps sole control. LoopFollow uses the same idea.
final class TransmitterWake: NSObject, CBCentralManagerDelegate {

    enum State: Equatable { case off, looking, ready, bluetoothOff }

    var onWake: (() -> Void)?
    var onState: ((State) -> Void)?

    let serial: String
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var stopped = false
    private let service = CBUUID(string: "FEBC")
    private var name: String { "Dexcom" + serial.suffix(2) }
    private var idKey: String { "wake.peripheral." + serial }

    init(serial: String) {
        self.serial = serial.uppercased()
        super.init()
    }

    func start() {
        central = CBCentralManager(delegate: self, queue: nil, options: nil)
    }

    func stop() {
        stopped = true
        central?.stopScan()
        // Drops only Gluco's share of the link. The Dexcom app keeps its own.
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        central = nil
    }

    private func wait(for p: CBPeripheral) {
        peripheral = p
        central?.connect(p, options: nil)   // iOS holds this until it wakes
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            if central.state == .poweredOff || central.state == .unauthorized { onState?(.bluetoothOff) }
            return
        }
        if let s = UserDefaults.standard.string(forKey: idKey), let id = UUID(uuidString: s),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            onState?(.ready)
            wait(for: known)
        } else {
            onState?(.looking)
            central.scanForPeripherals(withServices: [service], options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let n = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        guard n.caseInsensitiveCompare(name) == .orderedSame else { return }
        central.stopScan()
        UserDefaults.standard.set(p.identifier.uuidString, forKey: idKey)
        wait(for: p)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        onState?(.ready)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        retry(p)
    }

    /// The transmitter has finished with the Dexcom app and gone back to sleep.
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard !stopped else { return }
        retry(p)
        onWake?()
    }

    private func retry(_ p: CBPeripheral) {
        // A short gap, so this wake isn't counted twice.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self, !self.stopped, self.central?.state == .poweredOn else { return }
            self.central?.connect(p, options: nil)
        }
    }
}
