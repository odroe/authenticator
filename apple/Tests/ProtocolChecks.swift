import CryptoKit
import Foundation

/// Standalone checks use only an ephemeral key and the public RFC 6238 secret.
@main
struct ProtocolChecks {
    static func main() throws {
        let domain = "example.invalid"
        let key = P256.Signing.PrivateKey()
        let registration = WebAuthn.registration(domain: domain, key: key.publicKey)
        let auth = Data(registration.object.suffix(164))
        precondition(auth.prefix(32) == Data(SHA256.hash(data: Data(domain.utf8))))
        precondition(auth[32] == 0x45 && auth[53] == 0 && auth[54] == 32)
        precondition(auth[55..<87] == registration.id)
        let cose = Data(auth.suffix(77))
        precondition(cose.prefix(10) == Data([0xa5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 32]))
        let publicKey = try P256.Signing.PublicKey(
            x963Representation: Data([4]) + cose[10..<42] + cose.suffix(32))
        let hash = Data(SHA256.hash(data: Data("synthetic challenge".utf8)))
        let response = try WebAuthn.assertion(domain: domain, hash: hash, key: key)
        let signature = try P256.Signing.ECDSASignature(derRepresentation: response.signature)
        precondition(response.auth.count == 37 && response.auth[32] == 5)
        precondition(publicKey.isValidSignature(signature, for: response.auth + hash))
        let unrelated = WebAuthn.authenticatorData(domain: "other.invalid", registration: false)
        precondition(!publicKey.isValidSignature(signature, for: unrelated + hash))

        let token = Token(type: "TOTP", format: "decimal", algorithm: "sha1",
                          secret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", period: 30, digits: 8)
        let code = try token.code(at: Date(timeIntervalSince1970: 59))
        precondition(code == "94287082")
        print("Verified attestation, ES256 assertion, relying party binding and RFC 6238.")
    }
}
