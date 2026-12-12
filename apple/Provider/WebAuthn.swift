import CryptoKit
import Foundation

/// Only backed-up, multi-device ES256 credentials are eligible for AutoFill.
/// Called after interactive device-owner verification. No signature counter.
enum WebAuthn {
    static func authenticatorData(_ passkey: Passkey, registration: Bool) throws -> Data {
        guard passkey.backup != nil else { throw VaultFailure.unsupported }
        var data = Data(SHA256.hash(data: Data(passkey.domain.utf8)))
        data.append(registration ? 0x5d : 0x1d) // UP, UV, BE, BS and (for registration) AT.
        data.append(contentsOf: [0, 0, 0, 0])
        return data
    }

    static func registration(_ passkey: Passkey, key: P256.Signing.PublicKey) throws -> Data {
        let point = key.x963Representation
        guard passkey.credentialID == Data(SHA256.hash(data: point)) else { throw VaultFailure.damaged }
        var auth = try authenticatorData(passkey, registration: true)
        auth += Data(repeating: 0, count: 16) // No identifying AAGUID.
        auth.append(contentsOf: [0x00, 0x20])
        auth += passkey.credentialID
        // COSE_Key {1: EC2, 3: ES256, -1: P-256, -2: x, -3: y}.
        auth.append(contentsOf: [0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20])
        auth += point[1..<33]
        auth.append(contentsOf: [0x22, 0x58, 0x20])
        auth += point[33..<65]
        // CBOR none attestation with a fixed-size ES256 authenticatorData.
        var object = Data([0xa3, 0x63]) + Data("fmt".utf8) + Data([0x64]) + Data("none".utf8)
        object += Data([0x67]) + Data("attStmt".utf8) + Data([0xa0])
        object += Data([0x68]) + Data("authData".utf8) + Data([0x58, UInt8(auth.count)]) + auth
        return object
    }

    static func assertion(_ passkey: Passkey, hash: Data, key: P256.Signing.PrivateKey) throws -> (auth: Data, signature: Data) {
        guard hash.count == 32 else { throw VaultFailure.unsupported }
        let auth = try authenticatorData(passkey, registration: false)
        return (auth, try key.signature(for: auth + hash).derRepresentation)
    }
}
