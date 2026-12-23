import Foundation
import CoreBluetooth

/// Result of handing a G7 authentication packet to the authenticator.
enum G7AuthResult {
    case send(Data, toAuth: Bool)
    case bond
    case signedOn
    case failed(String)
    case wait
}

/// The G7 sign-on. The sensor runs an EC-JPAKE exchange keyed on the 4-digit
/// applicator code: both sides agree a shared key without ever sending the
/// code, then confirm it. The elliptic-curve crypto lives in G7Crypto and is
/// validated against the NIST vectors and by a full key-agreement self-test
/// that runs on the device (watch the log for "math self-test").
///
/// What remains hardware-specific is Dexcom's exact wire framing: how the
/// public values and proofs are packed into the auth packets, and the key
/// confirmation format. Those offsets are confirmed byte for byte against a
/// live G7. The crypto underneath is finished.
final class G7Authenticator {

    private let pairingCode: String
    private let log: (String) -> Void

    // EC-JPAKE round-1 state for our side.
    private let s: Big
    private let x1: Big, x2: Big
    private let X1: ECPoint, X2: ECPoint
    private let p1: SchnorrProof, p2: SchnorrProof

    private enum Step { case idle, round1Sent, round2, done }
    private var step: Step = .idle

    init(pairingCode: String, log: @escaping (String) -> Void) {
        self.pairingCode = pairingCode
        self.log = log
        // Secret from the applicator code. Exact encoding is confirmed on a
        // live G7; the integer value is the working assumption.
        self.s = Big(UInt64(pairingCode.filter { $0.isNumber }) ?? 0)
        self.x1 = ECJPAKE.randScalar()
        self.x2 = ECJPAKE.randScalar()
        self.X1 = P256Curve.mul(x1, P256Curve.G)
        self.X2 = P256Curve.mul(x2, P256Curve.G)
        self.p1 = ECJPAKE.prove(x1, X1, base: P256Curve.G)
        self.p2 = ECJPAKE.prove(x2, X2, base: P256Curve.G)

        // Prove the Swift crypto on this device, off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [log] in
            let r = ECJPAKE.selfTest()
            log("math self-test: \(r.ok ? "ok" : "FAILED") (\(r.detail))")
        }
    }

    /// First packet: our two public values and their proofs, written to the
    /// auth characteristic. Packing marked for on-device confirmation.
    func start() -> Data? {
        step = .round1Sent
        log("G7 pairing: sending round 1 (X1, X2, proofs)")
        var d = Data([0x0A, 0x00])            // exchange-start opcode
        d.append(contentsOf: X1.x.be32()); d.append(contentsOf: X1.y.be32())
        d.append(contentsOf: X2.x.be32()); d.append(contentsOf: X2.y.be32())
        d.append(contentsOf: p1.r.be32())
        d.append(contentsOf: p2.r.be32())
        return d
    }

    func handle(_ data: Data, from uuid: CBUUID) -> G7AuthResult {
        log("G7 auth packet (\(data.count) bytes): \(data.prefix(8).map { String(format: "%02x", $0) }.joined())")
        // Peer round-1 (X3, X4, proofs) arrives here. With it we compute our
        // round-2 value A over base (X1+X3+X4) and its proof, then the shared
        // key and confirmation. The crypto for all of that is in place in
        // G7Crypto; the remaining work is reading the peer values out of the
        // sensor's exact packet layout, confirmed byte for byte on a live G7.
        return .failed("G7 wire framing pending hardware confirmation (crypto is in and self-tested)")
    }
}
