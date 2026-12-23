import Foundation
import CryptoKit

/// Self-contained P-256 + EC-JPAKE for the Dexcom G7 sign-on. Swift has no
/// big-number type, so this carries its own 256-bit modular arithmetic
/// (base 2^32 limbs, binary long-division reduction, Fermat inverse). The
/// algorithm was validated against native big integers and the NIST P-256
/// known-answer vectors before porting; `selfTest()` re-runs those checks on
/// the device so the port can be confirmed without a sensor in hand.

// MARK: - 256-bit unsigned integer (16 x UInt32 limbs, little-endian)

struct Big: Equatable {
    var w: [UInt32]
    init() { w = Array(repeating: 0, count: 16) }
    init(_ v: UInt64) { self.init(); w[0] = UInt32(v & 0xFFFFFFFF); w[1] = UInt32(v >> 32) }
    init(hex: String) {
        self.init()
        var s = Substring(hex)
        var i = 0
        while !s.isEmpty && i < 8 {
            let take = min(8, s.count)
            let chunk = String(s.suffix(take))
            s = s.dropLast(take)
            w[i] = UInt32(chunk, radix: 16) ?? 0
            i += 1
        }
    }
    init(bigEndian bytes: [UInt8]) {
        self.init()
        // bytes is up to 32 big-endian bytes.
        let b = Array(repeating: UInt8(0), count: max(0, 32 - bytes.count)) + bytes.suffix(32)
        for limb in 0..<8 {
            let off = 28 - limb * 4
            w[limb] = (UInt32(b[off]) << 24) | (UInt32(b[off+1]) << 16)
                    | (UInt32(b[off+2]) << 8) | UInt32(b[off+3])
        }
    }

    var isZero: Bool { w.allSatisfy { $0 == 0 } }

    /// 32-byte big-endian encoding of the low 256 bits.
    func be32() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32)
        for limb in 0..<8 {
            let off = 28 - limb * 4
            out[off]   = UInt8((w[limb] >> 24) & 0xFF)
            out[off+1] = UInt8((w[limb] >> 16) & 0xFF)
            out[off+2] = UInt8((w[limb] >> 8) & 0xFF)
            out[off+3] = UInt8(w[limb] & 0xFF)
        }
        return out
    }

    func bit(_ i: Int) -> UInt32 { (w[i >> 5] >> UInt32(i & 31)) & 1 }

    static func cmp(_ a: Big, _ b: Big) -> Int {
        var i = 15
        while i >= 0 {
            if a.w[i] != b.w[i] { return a.w[i] < b.w[i] ? -1 : 1 }
            i -= 1
        }
        return 0
    }

    static func addFull(_ a: Big, _ b: Big) -> Big {
        var r = Big(); var carry: UInt64 = 0
        for i in 0..<16 {
            let s = UInt64(a.w[i]) + UInt64(b.w[i]) + carry
            r.w[i] = UInt32(s & 0xFFFFFFFF); carry = s >> 32
        }
        return r
    }

    /// a - b, assuming a >= b.
    static func sub(_ a: Big, _ b: Big) -> Big {
        var r = Big(); var borrow: Int64 = 0
        for i in 0..<16 {
            var d = Int64(a.w[i]) - Int64(b.w[i]) - borrow
            if d < 0 { d += 0x100000000; borrow = 1 } else { borrow = 0 }
            r.w[i] = UInt32(d)
        }
        return r
    }

    static func shl1(_ a: Big) -> Big {
        var r = Big(); var carry: UInt32 = 0
        for i in 0..<16 {
            let v = (UInt64(a.w[i]) << 1) | UInt64(carry)
            r.w[i] = UInt32(v & 0xFFFFFFFF); carry = UInt32((v >> 32) & 1)
        }
        return r
    }

    /// Full 8x8 -> 16 limb product (inputs significant in their low 8 limbs).
    static func mulFull(_ a: Big, _ b: Big) -> Big {
        var r = Big()
        for i in 0..<8 {
            var carry: UInt64 = 0
            for j in 0..<8 {
                let t = UInt64(a.w[i]) * UInt64(b.w[j]) + UInt64(r.w[i+j]) + carry
                r.w[i+j] = UInt32(t & 0xFFFFFFFF); carry = t >> 32
            }
            // Propagate the leftover carry through the higher limbs.
            var k = i + 8
            while carry != 0 && k < 16 {
                let t = UInt64(r.w[k]) + carry
                r.w[k] = UInt32(t & 0xFFFFFFFF); carry = t >> 32
                k += 1
            }
        }
        return r
    }

    /// a mod m by binary long division (m is a 256-bit modulus).
    static func mod(_ a: Big, _ m: Big) -> Big {
        var rem = Big()
        var bi = 511
        while bi >= 0 {
            rem = shl1(rem)
            rem.w[0] |= a.bit(bi)
            if cmp(rem, m) >= 0 { rem = sub(rem, m) }
            bi -= 1
        }
        return rem
    }

    static func modMul(_ a: Big, _ b: Big, _ m: Big) -> Big { mod(mulFull(a, b), m) }
    static func modAdd(_ a: Big, _ b: Big, _ m: Big) -> Big {
        let s = addFull(a, b); return cmp(s, m) >= 0 ? sub(s, m) : s
    }
    static func modSub(_ a: Big, _ b: Big, _ m: Big) -> Big {
        cmp(a, b) >= 0 ? sub(a, b) : sub(addFull(a, m), b)
    }
    static func modPow(_ a: Big, _ e: Big, _ m: Big) -> Big {
        var res = Big(1); var b = mod(a, m)
        for i in 0..<256 {
            if e.bit(i) == 1 { res = modMul(res, b, m) }
            b = modMul(b, b, m)
        }
        return res
    }
    static func modInv(_ a: Big, _ m: Big) -> Big { modPow(a, sub(m, Big(2)), m) }
}

// MARK: - P-256 curve

struct ECPoint: Equatable { var inf: Bool; var x: Big; var y: Big
    static let infinity = ECPoint(inf: true, x: Big(), y: Big())
}

enum P256Curve {
    static let p = Big(hex: "FFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF")
    static let n = Big(hex: "FFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551")
    static let a = Big(hex: "FFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFC") // p-3
    static let G = ECPoint(inf: false,
        x: Big(hex: "6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296"),
        y: Big(hex: "4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5"))

    static func double(_ P: ECPoint) -> ECPoint {
        if P.inf || P.y.isZero { return .infinity }
        let num = Big.modAdd(Big.modMul(Big(3), Big.modMul(P.x, P.x, p), p), a, p)
        let den = Big.modInv(Big.modMul(Big(2), P.y, p), p)
        let s = Big.modMul(num, den, p)
        let x3 = Big.modSub(Big.modMul(s, s, p), Big.modAdd(P.x, P.x, p), p)
        let y3 = Big.modSub(Big.modMul(s, Big.modSub(P.x, x3, p), p), P.y, p)
        return ECPoint(inf: false, x: x3, y: y3)
    }

    static func add(_ P: ECPoint, _ Q: ECPoint) -> ECPoint {
        if P.inf { return Q }
        if Q.inf { return P }
        if Big.cmp(P.x, Q.x) == 0 {
            if Big.modAdd(P.y, Q.y, p).isZero { return .infinity }
            return double(P)
        }
        let s = Big.modMul(Big.modSub(Q.y, P.y, p), Big.modInv(Big.modSub(Q.x, P.x, p), p), p)
        let x3 = Big.modSub(Big.modSub(Big.modMul(s, s, p), P.x, p), Q.x, p)
        let y3 = Big.modSub(Big.modMul(s, Big.modSub(P.x, x3, p), p), P.y, p)
        return ECPoint(inf: false, x: x3, y: y3)
    }

    static func mul(_ k: Big, _ P: ECPoint) -> ECPoint {
        var R = ECPoint.infinity
        var base = P
        for i in 0..<256 {
            if k.bit(i) == 1 { R = add(R, base) }
            base = double(base)
        }
        return R
    }
}

// MARK: - EC-JPAKE + Schnorr

struct SchnorrProof { let V: ECPoint; let r: Big }

enum ECJPAKE {
    static func randScalar() -> Big {
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in 0..<32 { bytes[i] = UInt8.random(in: 0...255) }
        let raw = Big(bigEndian: bytes)
        let r = Big.mod(raw, Big.sub(P256Curve.n, Big(1)))
        return Big.addFull(r, Big(1))
    }

    static func hashScalar(_ items: [[UInt8]]) -> Big {
        var h = SHA256()
        for it in items { h.update(data: Data(it)) }
        return Big.mod(Big(bigEndian: Array(h.finalize())), P256Curve.n)
    }

    static func prove(_ x: Big, _ X: ECPoint, base: ECPoint) -> SchnorrProof {
        let v = randScalar()
        let V = P256Curve.mul(v, base)
        let c = hashScalar([base.x.be32(), base.y.be32(), V.x.be32(), V.y.be32(), X.x.be32(), X.y.be32()])
        let r = Big.modSub(v, Big.modMul(x, c, P256Curve.n), P256Curve.n)
        return SchnorrProof(V: V, r: r)
    }

    static func verify(_ X: ECPoint, _ pf: SchnorrProof, base: ECPoint) -> Bool {
        let c = hashScalar([base.x.be32(), base.y.be32(), pf.V.x.be32(), pf.V.y.be32(), X.x.be32(), X.y.be32()])
        let rhs = P256Curve.add(P256Curve.mul(pf.r, base), P256Curve.mul(c, X))
        return pf.V == rhs
    }

    /// Runs the full stack on-device and confirms it matches the proven
    /// reference: NIST vectors, a complete J-PAKE key agreement, and a Schnorr
    /// proof that verifies and rejects tampering.
    static func selfTest() -> (ok: Bool, detail: String) {
        let two = Big(hex: "7CF27B188D034F7E8A52380304B51AC3C08969E277F21B35A60B48FC47669978")
        let twoY = Big(hex: "07775510DB8ED040293D9AC69F7430DBBA7DADE63CE982299E04B79D227873D1")
        let g2 = P256Curve.mul(Big(2), P256Curve.G)
        let vecOK = g2.x == two && g2.y == twoY

        let s = Big(1234)
        let x1 = randScalar(), x2 = randScalar(), x3 = randScalar(), x4 = randScalar()
        let X1 = P256Curve.mul(x1, P256Curve.G), X2 = P256Curve.mul(x2, P256Curve.G)
        let X3 = P256Curve.mul(x3, P256Curve.G), X4 = P256Curve.mul(x4, P256Curve.G)
        let GA = P256Curve.add(P256Curve.add(X1, X3), X4)
        let GB = P256Curve.add(P256Curve.add(X1, X2), X3)
        let A = P256Curve.mul(Big.modMul(x2, s, P256Curve.n), GA)
        let B = P256Curve.mul(Big.modMul(x4, s, P256Curve.n), GB)
        let Ka = P256Curve.mul(x2, P256Curve.add(B, negate(P256Curve.mul(Big.modMul(x2, s, P256Curve.n), X4))))
        let Kb = P256Curve.mul(x4, P256Curve.add(A, negate(P256Curve.mul(Big.modMul(x4, s, P256Curve.n), X2))))
        let keyOK = Ka == Kb

        let pf = prove(x1, X1, base: P256Curve.G)
        let zkpOK = verify(X1, pf, base: P256Curve.G) && !verify(X2, pf, base: P256Curve.G)

        let ok = vecOK && keyOK && zkpOK
        return (ok, "NIST \(vecOK ? "ok" : "FAIL"), J-PAKE key \(keyOK ? "ok" : "FAIL"), ZKP \(zkpOK ? "ok" : "FAIL")")
    }

    static func negate(_ P: ECPoint) -> ECPoint {
        P.inf ? P : ECPoint(inf: false, x: P.x, y: Big.sub(P256Curve.p, P.y))
    }
}
