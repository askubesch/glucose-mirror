import Foundation

/// Swift face of the vendored Libre 3 security handshake (Juggluco's crypto,
/// compiled into the app) and the AES-128-CCM data cipher. The C does the hard
/// math; this wraps it in typed calls the Bluetooth source drives in order.
///
/// Handshake order (client side), matching Juggluco's Libre3GattCallback:
///   1. begin
///   2. selectAppKey(savedAuthorization:)   // nil on a fresh pairing
///   3. setPatchCertificate(_:)             // 140 bytes, from the sensor
///   4. makeEphemeralPublicKey()            // 64 bytes, sent to the sensor
///   5. deriveRoot(patchEphemeralPublicKey:)// the sensor's ephemeral key
///   6. encryptChallengeReply(nonce:plain:) // nonce 7, plain 36 -> 40
///   7. decryptChallengeResponse(nonce:cipher:) // 60 -> 56, then verify r1/r2
///   8. exportSavedAuthorization()          // 149, kept for reconnects
final class Libre3Handshake {

    enum HandshakeError: Error { case create, step(String, Int32) }

    // Fixed protocol lengths (mirror the C enum in libre3_app_core.h).
    static let certLen = 140
    static let ephemeralPublicLen = 64
    static let challengeReplyPlainLen = 36
    static let challengeReplyCryptLen = 40
    static let challengeResponseCryptLen = 60
    static let challengeResponsePlainLen = 56
    static let savedAuthorizationLen = 149
    static let nonceLen = 7

    private var ctx: UnsafeMutablePointer<l3_sensor_security_context>?
    private var scratch: UnsafeMutableRawPointer?

    /// Wire the entropy source once per process. Safe to call repeatedly.
    static let entropyReady: Bool = { l3_openssl_symbols_init() }()

    init() throws {
        _ = Libre3Handshake.entropyReady
        // The flat core needs only an entropy callback in the config; iOS feeds
        // it from Security.framework, same source the C init wires globally.
        var config = l3_security_engine_config()
        config.entropy = { (_, out, outLen) -> Int32 in
            guard let out = out else { return 0 }
            return SecRandomCopyBytes(kSecRandomDefault, outLen, out) == errSecSuccess ? 1 : 0
        }
        config.entropy_user = nil
        guard let c = l3_sensor_security_context_create(&config) else { throw HandshakeError.create }
        ctx = c

        // Give the authorization step its scratch workspace so it never allocates.
        let size = l3_sensor_security_authorization_scratch_size()
        if size > 0 {
            let align = max(l3_sensor_security_authorization_scratch_alignment(), MemoryLayout<UInt>.alignment)
            let mem = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: align)
            scratch = mem
            let rc = l3_sensor_security_set_authorization_scratch(ctx, mem, size)
            if rc != 0 { throw HandshakeError.step("set_authorization_scratch", rc) }
        }
    }

    deinit {
        if let ctx = ctx { l3_sensor_security_context_destroy(ctx) }
        scratch?.deallocate()
    }

    func begin() throws {
        let rc = l3_sensor_security_begin_handshake(ctx)
        if rc != 0 { throw HandshakeError.step("begin", rc) }
    }

    /// securityVersion comes from the sensor's patchInfo; savedAuthorization is
    /// a stored 149-byte blob from a prior pairing, or nil for a fresh one.
    func selectAppKey(securityVersion: UInt32, savedAuthorization: Data?) throws {
        let rc: Int32 = (savedAuthorization ?? Data()).withUnsafeBytes { raw in
            let p = raw.bindMemory(to: UInt8.self).baseAddress
            return l3_sensor_security_select_app_key_and_saved_authorization(
                ctx, UInt32(securityVersion),
                savedAuthorization == nil ? nil : p,
                savedAuthorization?.count ?? 0)
        }
        if rc != 0 { throw HandshakeError.step("selectAppKey", rc) }
    }

    func setPatchCertificate(_ cert: Data) throws {
        let rc: Int32 = cert.withUnsafeBytes { raw in
            l3_sensor_security_set_patch_certificate(ctx, raw.bindMemory(to: UInt8.self).baseAddress, cert.count)
        }
        if rc != 0 { throw HandshakeError.step("setPatchCertificate", rc) }
    }

    func makeEphemeralPublicKey() throws -> Data {
        var out = [UInt8](repeating: 0, count: Libre3Handshake.ephemeralPublicLen)
        let rc = l3_sensor_security_create_ephemeral_public_key_into(ctx, &out)
        if rc != 0 { throw HandshakeError.step("makeEphemeralPublicKey", rc) }
        return Data(out)
    }

    func deriveRoot(patchEphemeralPublicKey key: Data) throws {
        let rc: Int32 = key.withUnsafeBytes { raw in
            l3_sensor_security_derive_authorization_root(ctx, raw.bindMemory(to: UInt8.self).baseAddress, key.count)
        }
        if rc != 0 { throw HandshakeError.step("deriveRoot", rc) }
    }

    func encryptChallengeReply(nonce: Data, plain: Data) throws -> Data {
        var out = [UInt8](repeating: 0, count: Libre3Handshake.challengeReplyCryptLen)
        let rc: Int32 = nonce.withUnsafeBytes { n in
            plain.withUnsafeBytes { p in
                l3_sensor_security_encrypt_challenge_reply_into(
                    ctx, n.bindMemory(to: UInt8.self).baseAddress, nonce.count,
                    p.bindMemory(to: UInt8.self).baseAddress, plain.count, &out)
            }
        }
        if rc != 0 { throw HandshakeError.step("encryptChallengeReply", rc) }
        return Data(out)
    }

    func decryptChallengeResponse(nonce: Data, cipher: Data) throws -> Data {
        var out = [UInt8](repeating: 0, count: Libre3Handshake.challengeResponsePlainLen)
        let rc: Int32 = nonce.withUnsafeBytes { n in
            cipher.withUnsafeBytes { c in
                l3_sensor_security_decrypt_challenge_response_into(
                    ctx, n.bindMemory(to: UInt8.self).baseAddress, nonce.count,
                    c.bindMemory(to: UInt8.self).baseAddress, cipher.count, &out)
            }
        }
        if rc != 0 { throw HandshakeError.step("decryptChallengeResponse", rc) }
        return Data(out)
    }

    func exportSavedAuthorization() throws -> Data {
        var out = [UInt8](repeating: 0, count: Libre3Handshake.savedAuthorizationLen)
        let rc = l3_sensor_security_export_saved_authorization_into(ctx, &out)
        if rc != 0 { throw HandshakeError.step("exportSavedAuthorization", rc) }
        return Data(out)
    }
}

/// The post-handshake data cipher (AES-128-CCM). kEnc/ivEnc come out of the
/// 56-byte decrypted challenge response (bytes 32..48 and 48..56).
struct Libre3DataCipher {
    let key: [UInt8]   // 16
    let iv: [UInt8]    // 8

    init(key: Data, iv: Data) { self.key = [UInt8](key); self.iv = [UInt8](iv) }

    /// Decrypt one BLE payload. kind 5 is the live glucose stream.
    func decrypt(_ packet: Data, kind: Int32 = 5) -> Data? {
        guard key.count == 16, iv.count == 8, packet.count >= 6 else { return nil }
        var out = [UInt8](repeating: 0, count: packet.count)
        let n: Int32 = packet.withUnsafeBytes { raw in
            l3_data_cipher_decrypt(key, iv, kind,
                                   raw.bindMemory(to: UInt8.self).baseAddress, Int32(packet.count),
                                   &out, Int32(out.count))
        }
        guard n >= 0 else { return nil }
        return Data(out.prefix(Int(n)))
    }
}

/// The 29-byte `oneminute` plaintext a glucose packet decrypts to.
struct Libre3Minute {
    let lifeCount: Int
    let mgDl: Int
    let trend: Int
    let rate: Double     // mg/dL per minute; NaN when unknown

    /// Abbott's validity window; outside it the reading is a sensor error.
    var isValid: Bool { mgDl >= 39 && mgDl <= 501 }

    init?(_ plain: Data) {
        guard plain.count >= 29 else { return nil }
        let b = [UInt8](plain)
        func u16(_ i: Int) -> Int { Int(b[i]) | (Int(b[i + 1]) << 8) }
        func i16(_ i: Int) -> Int { let v = u16(i); return v >= 0x8000 ? v - 0x10000 : v }
        lifeCount = u16(0)
        mgDl = u16(2)
        trend = Int(b[14] & 0x07)
        let roc = i16(4)
        if roc == -32768 {
            rate = trend != 0 ? (Double(trend) - 3.0) * 1.3 : Double.nan
        } else {
            rate = Double(roc) / 100.0
        }
    }
}
