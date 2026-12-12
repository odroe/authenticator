import CommonCrypto
import CryptoKit
import Foundation
import LocalAuthentication

/// A single WebAuthn credential, independent of the login database. Only the
/// encrypted representation can be written to a document or shared storage.
struct PasskeyArchive {
    let descriptor: Passkey
    let key: P256.Signing.PrivateKey

    init(domain: String, username: String, userHandle: Data) {
        let key = P256.Signing.PrivateKey()
        self.key = key
        descriptor = Passkey(domain: domain, username: username, userHandle: userHandle,
                             credentialID: Data(SHA256.hash(data: key.publicKey.x963Representation)))
    }

    init(local: Passkey, context: LAContext) throws {
        key = try local.privateKey(context: context)
        // The storage location belongs to each device, not the credential.
        var descriptor = local
        descriptor.backup = nil
        self.descriptor = descriptor
    }

    private struct Payload: Codable {
        let descriptor: Passkey
        let secret: Data
    }

    func seal(using key: SymmetricKey, context: Data) throws -> Data {
        let payload = Payload(descriptor: descriptor, secret: self.key.rawRepresentation)
        let box = try AES.GCM.seal(JSONEncoder().encode(payload), using: key, authenticating: context)
        guard let data = box.combined else { throw VaultFailure.damaged }
        return data
    }

    init(opening data: Data, using key: SymmetricKey, context: Data) throws {
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: context)
        let payload = try JSONDecoder().decode(Payload.self, from: plain)
        let descriptor = payload.descriptor
        guard !descriptor.domain.isEmpty, (1...64).contains(descriptor.userHandle.count),
              descriptor.domain.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\?#@:")
                .union(.whitespacesAndNewlines).union(.controlCharacters)) == nil else {
            throw VaultFailure.damaged
        }
        self.key = try descriptor.validatedKey(payload.secret)
        self.descriptor = descriptor
    }

    // OAPK v1: 5-byte header, 16-byte salt, AES-GCM combined nonce, ciphertext
    // and tag. The version fixes the KDF so an imported file can't select a cost.
    private static let header = Data([0x4f, 0x41, 0x50, 0x4b, 1])
    static let fileLimit = 64 * 1024

    func file(password: String) throws -> Data {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = try Self.derive(password, salt: salt)
        let prefix = Self.header + salt
        let data = try prefix + seal(using: key, context: prefix)
        guard data.count <= Self.fileLimit else { throw VaultFailure.unsupported }
        return data
    }

    init(file: Data, password: String) throws {
        let size = Self.header.count + 16
        guard file.count <= Self.fileLimit, file.count >= size + 28, file.starts(with: Self.header) else {
            throw VaultFailure.damaged
        }
        let prefix = file.prefix(size)
        let key = try Self.derive(password, salt: prefix.suffix(16))
        try self.init(opening: file.dropFirst(size), using: key, context: prefix)
    }

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        let phrase = password.precomposedStringWithCanonicalMapping
        var result = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), phrase, phrase.utf8.count,
                                  bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                                  CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &result, 32)
        }
        guard status == kCCSuccess else { throw VaultFailure.unavailable }
        return SymmetricKey(data: result)
    }
}
