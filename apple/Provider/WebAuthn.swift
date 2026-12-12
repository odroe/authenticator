import CryptoKit
import Foundation

/// Device-bound ES256 credentials. No attestation, no backup eligibility,
/// no signature counter. Called after interactive device-owner verification.
enum WebAuthn {
    static func authenticatorData(domain: String, registration: Bool) -> Data {
        var data = Data(SHA256.hash(data: Data(domain.utf8)))
        data.append(registration ? 0x45 : 0x05) // UP, UV and (for registration) AT.
        data.append(contentsOf: [0, 0, 0, 0])
        return data
    }

    static func registration(domain: String, key: P256.Signing.PublicKey) -> (id: Data, object: Data) {
        let point = key.x963Representation
        let id = Data(SHA256.hash(data: point))
        var auth = authenticatorData(domain: domain, registration: true)
        auth += Data(repeating: 0, count: 16) // No identifying AAGUID.
        auth.append(contentsOf: [0x00, 0x20])
        auth += id
        // COSE_Key {1: EC2, 3: ES256, -1: P-256, -2: x, -3: y}.
        auth.append(contentsOf: [0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20])
        auth += point[1..<33]
        auth.append(contentsOf: [0x22, 0x58, 0x20])
        auth += point[33..<65]
        // CBOR none attestation with a fixed-size ES256 authenticatorData.
        var object = Data([0xa3, 0x63]) + Data("fmt".utf8) + Data([0x64]) + Data("none".utf8)
        object += Data([0x67]) + Data("attStmt".utf8) + Data([0xa0])
        object += Data([0x68]) + Data("authData".utf8) + Data([0x58, UInt8(auth.count)]) + auth
        return (id, object)
    }

    static func assertion(domain: String, hash: Data, key: P256.Signing.PrivateKey) throws -> (auth: Data, signature: Data) {
        guard hash.count == 32 else { throw VaultFailure.unsupported }
        let auth = authenticatorData(domain: domain, registration: false)
        return (auth, try key.signature(for: auth + hash).derRepresentation)
    }
}
