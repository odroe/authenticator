import AuthenticationServices
import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct Passkey: Codable, Equatable {
    enum Backup: String, Codable { case file, iCloud }

    let domain: String
    let username: String
    let userHandle: Data
    let credentialID: Data
    // Missing on device-only credentials from older development builds.
    var backup: Backup?

    var id: String { credentialID.base64EncodedString() }

    @available(iOS 17.0, macOS 14.0, *)
    var identity: ASPasskeyCredentialIdentity {
        ASPasskeyCredentialIdentity(relyingPartyIdentifier: domain, userName: username,
                                    credentialID: credentialID, userHandle: userHandle, recordIdentifier: id)
    }

    private static func query() throws -> [String: Any] {
        try SharedVault.keychainQuery(service: "odroe.ootp.authenticator.passkeys")
    }

    static func all() throws -> [Passkey] {
        var request = try query()
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let rows = result as? [[String: Any]] else {
            throw VaultFailure.unavailable
        }
        return try rows.map { row in
            guard let data = row[kSecAttrGeneric as String] as? Data else {
                throw VaultFailure.damaged
            }
            let key = try JSONDecoder().decode(Passkey.self, from: data)
            guard key.id == row[kSecAttrAccount as String] as? String else {
                throw VaultFailure.damaged
            }
            return key
        }
    }

    static func available(for domain: String) throws -> [Passkey] {
        try all().filter { $0.domain == domain && $0.backup != nil }
    }

    func store(_ privateKey: P256.Signing.PrivateKey) async throws {
        guard backup != nil else { throw VaultFailure.unsupported }
        var request = try Self.query()
        request[kSecAttrAccount as String] = id
        request[kSecAttrGeneric as String] = try JSONEncoder().encode(self)
        request[kSecValueData as String] = privateKey.rawRepresentation
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil
        ) else { throw VaultFailure.unavailable }
        request[kSecAttrAccessControl as String] = access
        switch SecItemAdd(request as CFDictionary, nil) {
        case errSecSuccess: await publish(removed: false)
        case errSecDuplicateItem: throw VaultFailure.duplicate
        default: throw VaultFailure.unavailable
        }
    }

    func privateKey(context: LAContext) throws -> P256.Signing.PrivateKey {
        var request = try Self.query()
        request[kSecAttrAccount as String] = id
        request[kSecReturnData as String] = true
        request[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { throw VaultFailure.unavailable }
        return try validatedKey(data)
    }

    func validatedKey(_ data: Data) throws -> P256.Signing.PrivateKey {
        let key = try P256.Signing.PrivateKey(rawRepresentation: data)
        guard Data(SHA256.hash(data: key.publicKey.x963Representation)) == credentialID else {
            throw VaultFailure.damaged
        }
        return key
    }

    func remove() async throws {
        var request = try Self.query()
        request[kSecAttrAccount as String] = id
        guard SecItemDelete(request as CFDictionary) == errSecSuccess else {
            throw VaultFailure.unavailable
        }
        await publish(removed: true)
    }

    // Only passkeys are published. Passwords and codes stay in the encrypted
    // database until the user opens the picker and verifies their identity.
    @available(iOS 17.0, macOS 14.0, *)
    static func autoFillStatus(refresh: Bool) async throws -> [String: Any] {
        let store = ASCredentialIdentityStore.shared
        guard await store.state().isEnabled else { return ["suggestions": false] }
        let keys = try all().filter { $0.backup != nil }
        if refresh { try await store.replaceCredentialIdentities(keys.map(\.identity)) }
        var status: [String: Any] = ["suggestions": true, "total": keys.count]
        if #available(iOS 17.4, macOS 14.4, *) {
            let saved = await store.credentialIdentities(credentialIdentityTypes: .passkey)
            let indexed = Set(saved.compactMap { ($0 as? ASPasskeyCredentialIdentity)?.credentialID })
            let active = Set(keys.map(\.credentialID))
            status["indexed"] = active.intersection(indexed).count
            status["current"] = active == indexed
        }
        return status
    }

    // The system suggestion index is optional. Wait for it before finishing
    // the extension so it can complete its work while the process is alive.
    private func publish(removed: Bool) async {
        guard #available(iOS 17.0, macOS 14.0, *) else { return }
        let store = ASCredentialIdentityStore.shared
        let state = await store.state()
        guard state.isEnabled else { return }
        if !state.supportsIncrementalUpdates {
            guard let all = try? Self.all() else { return }
            try? await store.replaceCredentialIdentities(all.filter { $0.backup != nil }.map(\.identity))
        } else if removed {
            try? await store.removeCredentialIdentities([identity])
        } else {
            try? await store.saveCredentialIdentities([identity])
        }
    }
}
