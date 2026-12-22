import Foundation
import CoreBluetooth

/// Result of handing a G7 authentication packet to the authenticator.
enum G7AuthResult {
    case send(Data, toAuth: Bool)   // write these bytes back (auth char, else backfill)
    case bond                        // ask iOS to bond
    case signedOn                    // handshake complete, glucose can be requested
    case failed(String)
    case wait                        // nothing to send yet
}

/// The G7 sign-on. The sensor runs a J-PAKE (password-authenticated) exchange
/// keyed on the 4-digit applicator code: the two sides agree a shared key
/// without ever sending the code, then confirm it.
///
/// J-PAKE over P-256 needs elliptic-curve point math (point addition and
/// scalar multiplication on arbitrary points, plus Schnorr zero-knowledge
/// proofs) that Apple's CryptoKit does not expose. The proven open drivers
/// each carry their own ~1,700-line curve module for exactly this. That module
/// is the one remaining piece: it is ported from the reference driver and
/// verified against a live G7, since the exchange can't be exercised off a real
/// sensor. The opcode flow and state machine around it are in place below.
final class G7Authenticator {

    private let pairingCode: String
    private let log: (String) -> Void

    private enum Step { case idle, exchange, confirm, done }
    private var step: Step = .idle

    init(pairingCode: String, log: @escaping (String) -> Void) {
        self.pairingCode = pairingCode
        self.log = log
    }

    /// First packet of the exchange, written to the auth characteristic.
    func start() -> Data? {
        step = .exchange
        log("G7 pairing: starting exchange")
        return Data([0x0A, 0x00])   // exchange-start opcode
    }

    /// Handle a packet from the auth (3535) or backfill (3538) characteristic.
    func handle(_ data: Data, from uuid: CBUUID) -> G7AuthResult {
        log("G7 auth packet (\(data.count) bytes): \(data.prefix(8).map { String(format: "%02x", $0) }.joined())")

        // The J-PAKE rounds (our public values + proofs, then the key
        // confirmation) are computed here. This is the curve module that gets
        // ported and bench-checked against the reference before it can answer.
        return .failed("J-PAKE crypto module pending port (verify on a live G7)")
    }
}
