import AuthenticationServices
import CloudKit
import CryptoKit
import Foundation

/// Standalone checks use only an ephemeral key and the public RFC 6238 secret.
@main
struct ProtocolChecks {
    static func verifyCloudRecords() throws {
        let key = SymmetricKey(size: .bits256)
        let cipher = ReplicaCipher(owner: "first", replica: "one", key: key)
        precondition(cipher.recognizes(cipher.proof))
        let value = "示例 · mira"
        let first = try cipher.seal(value, id: "item")
        let second = try cipher.seal(value, id: "item")
        let tombstone = try cipher.seal("", id: "item")
        precondition(first != second)
        precondition((try? cipher.open(first, id: "item")) == value)
        precondition((try? cipher.open(tombstone, id: "item")) == "")
        precondition((try? cipher.open(tombstone, id: "other")) == nil)
        var corrupted = first
        corrupted[corrupted.count - 1] ^= 1
        precondition((try? cipher.open(corrupted, id: "item")) == nil)
        for foreign in [
            ReplicaCipher(owner: "other", replica: "one", key: key),
            ReplicaCipher(owner: "first", replica: "two", key: key),
            ReplicaCipher(owner: "first", replica: "one", key: SymmetricKey(size: .bits256))
        ] {
            precondition(!foreign.recognizes(cipher.proof))
            precondition((try? foreign.open(first, id: "item")) == nil)
        }
        print("Verified replica proofs, record binding, randomized encryption and authenticated tombstones.")

        // CKRecord is local. No CKContainer, authentication or network access.
        let item = PasskeyArchive(domain: "example.invalid", username: "mira", userHandle: Data([3]))
        let zone = CKRecordZone(zoneName: "Ephemeral").zoneID
        let record = try cipher.record(for: item, in: zone)
        let retry = try cipher.record(for: item, in: zone)
        precondition(record.recordID == retry.recordID && record.allKeys() == ["sealed"])
        precondition(record["sealed"] as? Data != retry["sealed"] as? Data)
        let recovered = try cipher.passkey(in: record)
        precondition(recovered.descriptor == item.descriptor)
        precondition(recovered.key.rawRepresentation == item.key.rawRepresentation)
        let moved = CKRecord(recordType: "VaultItem", recordID: .init(recordName: "other", zoneID: zone))
        moved["sealed"] = record["sealed"]
        precondition((try? cipher.passkey(in: moved)) == nil)
        let foreign = ReplicaCipher(owner: "other", replica: "one", key: key)
        precondition((try? foreign.passkey(in: record)) == nil)
        print("Verified passkey record privacy, idempotent identifiers, readback and owner binding.")
    }

    static func verifyPasskeyFile(domain: String) throws -> PasskeyArchive {
        let original = PasskeyArchive(domain: domain, username: "mira", userHandle: Data([0, 4, 255]))
        let phrase = "A sample passphrase · café"
        var file = try original.file(password: phrase)
        precondition(file.range(of: Data(domain.utf8)) == nil)
        precondition(file.range(of: original.key.rawRepresentation) == nil)
        let restored = try PasskeyArchive(file: file, password: phrase.decomposedStringWithCanonicalMapping)
        precondition(restored.descriptor == original.descriptor)
        precondition(original.key.publicKey.x963Representation == restored.key.publicKey.x963Representation)
        precondition((try? PasskeyArchive(file: file, password: "wrong")) == nil)
        file[file.count - 1] ^= 1
        precondition((try? PasskeyArchive(file: file, password: phrase)) == nil)
        print("Verified encrypted passkey recovery, Unicode passwords, tamper and wrong-password rejection.")
        return restored
    }

    static func main() throws {
        try verifyCloudRecords()
        let domain = "example.invalid"
        let restored = try verifyPasskeyFile(domain: domain)
        let key = restored.key
        var item = restored.descriptor
        precondition((try? WebAuthn.registration(item, key: key.publicKey)) == nil)
        item.backup = .file
        let registration = try WebAuthn.registration(item, key: key.publicKey)
        let auth = Data(registration.suffix(164))
        precondition(auth.prefix(32) == Data(SHA256.hash(data: Data(domain.utf8))))
        precondition(auth[32] == 0x5d && auth[53] == 0 && auth[54] == 32)
        precondition(auth[55..<87] == item.credentialID)
        let cose = Data(auth.suffix(77))
        precondition(cose.prefix(10) == Data([0xa5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 32]))
        let publicKey = try P256.Signing.PublicKey(
            x963Representation: Data([4]) + cose[10..<42] + cose.suffix(32))
        let hash = Data(SHA256.hash(data: Data("synthetic challenge".utf8)))
        let response = try WebAuthn.assertion(item, hash: hash, key: key)
        let signature = try P256.Signing.ECDSASignature(derRepresentation: response.signature)
        precondition(response.auth.count == 37 && response.auth[32] == 0x1d)
        precondition(publicKey.isValidSignature(signature, for: response.auth + hash))
        let unrelated = Data(SHA256.hash(data: Data("other.invalid".utf8))) + response.auth.suffix(5)
        precondition(!publicKey.isValidSignature(signature, for: unrelated + hash))

        let token = Token(type: "TOTP", format: "decimal", algorithm: "sha1",
                          secret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", period: 30, digits: 8)
        let code = try token.code(at: Date(timeIntervalSince1970: 59))
        precondition(code == "94287082")
        print("Verified attestation, ES256 assertion, relying party binding and RFC 6238.")

        if let path = CommandLine.arguments.dropFirst().first {
            let file = URL(fileURLWithPath: path)
            let key = String(repeating: "0123456789abcdef", count: 4)
            let vault = ProviderVault(file: file, key: key)
            let site = LoginSite(domain: "EXAMPLE.invalid")!
            precondition(site == LoginSite(url: "https://example.invalid:443/path?example=1"))
            precondition(site != LoginSite(url: "https://example.invalid:8443"))
            precondition(LoginSite(domain: "unrelated.invalid@example.invalid") == nil)
            let parent = ASCredentialServiceIdentifier(identifier: "example.invalid", type: .domain)
            let child = ASCredentialServiceIdentifier(identifier: "https://sub.example.invalid", type: .URL)
            let insecure = ASCredentialServiceIdentifier(identifier: "http://example.invalid", type: .URL)
            precondition(LoginSite([insecure, parent]) == nil)
            let childMatches = try vault.matching(LoginSite([child, parent])!)
            precondition(childMatches.count == 1 && childMatches[0].name == "another")
            let found = try vault.matching(site)
            precondition(found.count == 1 && found[0].name == "mira" && found[0].password == "synthetic")
            let filled = try found[0].otp?.code(at: Date(timeIntervalSince1970: 59))
            precondition(filled == code)
            let wrongKey = String(repeating: "0", count: 64)
            let rejected = try? ProviderVault(file: file, key: wrongKey).matching(site)
            precondition(rejected == nil)
            print("Verified Dart to Swift SQLCipher interoperability, exact host selection and wrong-key rejection.")

            let change = ProviderVault.PasswordChange(site: site, user: "mira", password: "new's 🔑")
            let target = try vault.target(for: change)
            precondition(target?.key == "expected")
            try vault.save(change, replacing: target)
            do {
                try vault.save(change, replacing: target)
                preconditionFailure("An edit cannot replace a stale version.")
            } catch VaultFailure.loginChanged {}
            let create = ProviderVault.PasswordChange(site: site, user: "mira'二", password: "created")
            let empty = try vault.target(for: create)
            precondition(empty == nil)
            try vault.save(create, replacing: nil)
            do {
                try vault.save(create, replacing: nil)
                preconditionFailure("A stale add cannot replace a concurrent insertion.")
            } catch VaultFailure.loginChanged {}
            let counter = ProviderVault.PasswordChange(site: LoginSite(domain: "local.invalid")!,
                                                       user: "mira", password: "local change")
            let device = try vault.target(for: counter)
            precondition(device?.deviceOnly == true)
            try vault.save(counter, replacing: device)
            print("Verified confirmed updates, stale rejection, insertions and device-only HOTP updates.")
        }
    }
}
