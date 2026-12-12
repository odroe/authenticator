import CloudKit
import CryptoKit
import Foundation
import Security

/// The manifest authenticates the replica. Each encrypted value, including an
/// empty tombstone, authenticates the owner, replica and opaque record ID.
struct ReplicaCipher {
    let owner: String
    let replica: String
    let key: SymmetricKey

    private var manifest: Data { Data((owner + replica).utf8) }
    var proof: Data { Data(HMAC<SHA256>.authenticationCode(for: manifest, using: key)) }

    func recognizes(_ proof: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: manifest, using: key)
    }

    private func context(_ id: String) -> Data { Data("vault/1/\(owner)/\(replica)/\(id)".utf8) }

    func seal(_ body: String, id: String) throws -> Data {
        let box = try AES.GCM.seal(Data(body.utf8), using: key, authenticating: context(id))
        guard let data = box.combined else { throw VaultFailure.damaged }
        return data
    }

    func open(_ data: Data, id: String) throws -> String {
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: context(id))
        guard let body = String(data: plain, encoding: .utf8) else { throw VaultFailure.damaged }
        return body
    }
}

struct CloudVault {
    let container = CKContainer(identifier: "iCloud.odroe.ootp.authenticator")
    let zone: CKRecordZone
    private let keyService: String
    var db: CKDatabase { container.privateCloudDatabase }

    init(zone: CKRecordZone = CKRecordZone(zoneName: "CredentialsV1"),
         keyService: String = "odroe.ootp.authenticator.replica") {
        self.zone = zone
        self.keyService = keyService
    }

    func owner() async throws -> String {
        let id = try await container.userRecordID()
        return Data(SHA256.hash(data: Data(id.recordName.utf8))).base64EncodedString()
    }

    func verifyOwner(_ expected: String) async throws {
        try Task.checkCancellation()
        guard try await owner() == expected else { throw VaultFailure.accountChanged }
        try Task.checkCancellation()
    }

    private func key(owner: String, replica: String, create: Bool) throws -> SymmetricKey {
        var query = try SharedVault.keychainQuery(service: keyService)
        query[kSecAttrSynchronizable as String] = true
        query[kSecAttrAccount as String] = owner + "/" + replica
        if create {
            let key = SymmetricKey(size: .bits256)
            query[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw VaultFailure.missingSyncKey }
            return key
        }
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, data.count == 32 else { throw VaultFailure.missingSyncKey }
        return SymmetricKey(data: data)
    }

    func enroll() async throws -> [String: String] {
        let cipher = try await open(create: true)
        return ["owner": cipher.owner, "replica": cipher.replica]
    }

    private var manifestID: CKRecord.ID { CKRecord.ID(recordName: "Manifest", zoneID: zone.zoneID) }

    /// A single create-only record elects the replica key. Browsing a second
    /// device's backups must never create a zone or a new encryption key.
    func open(create: Bool) async throws -> ReplicaCipher {
        let owner = try await owner()
        if create {
            do {
                _ = try await db.recordZone(for: zone.zoneID)
            } catch let error as CKError where [.zoneNotFound, .unknownItem].contains(error.code) {
                try await verifyOwner(owner)
                _ = try await db.save(zone)
            }
        }
        let manifest: CKRecord
        do {
            manifest = try await db.record(for: manifestID)
        } catch let error as CKError where create && error.code == .unknownItem {
            try await verifyOwner(owner)
            // A missing manifest does not mean a new vault. Check metadata
            // only, including for a zone left empty by interrupted enrollment.
            let page = try await db.recordZoneChanges(inZoneWith: zone.zoneID, since: nil,
                                                      desiredKeys: [], resultsLimit: 1)
            guard page.modificationResultsByID.isEmpty, page.deletions.isEmpty,
                  !page.moreComing else { throw VaultFailure.missingSyncKey }
            try await verifyOwner(owner)
            let replica = UUID().uuidString
            let key = try key(owner: owner, replica: replica, create: true)
            let initial = CKRecord(recordType: "VaultManifest", recordID: manifestID)
            initial["replica"] = replica
            initial["proof"] = ReplicaCipher(owner: owner, replica: replica, key: key).proof
            try await verifyOwner(owner)
            manifest = try await db.save(initial)
        }
        try await verifyOwner(owner)
        guard let replica = manifest["replica"] as? String else { throw VaultFailure.damaged }
        return try verifiedCipher(manifest, owner: owner, replica: replica)
    }

    /// A previously selected backup or enrolled vault is pinned to its
    /// original account. Check it before accessing even the zone manifest.
    func open(owner: String, replica: String) async throws -> ReplicaCipher {
        try await verifyOwner(owner)
        let manifest = try await db.record(for: manifestID)
        try Task.checkCancellation()
        return try verifiedCipher(manifest, owner: owner, replica: replica)
    }

    private func verifiedCipher(_ record: CKRecord, owner: String, replica: String) throws -> ReplicaCipher {
        let key = try key(owner: owner, replica: replica, create: false)
        let cipher = ReplicaCipher(owner: owner, replica: replica, key: key)
        guard record["replica"] as? String == replica, let proof = record["proof"] as? Data,
              cipher.recognizes(proof) else { throw VaultFailure.missingSyncKey }
        return cipher
    }

    func delta(since cursor: String?, allowRemovals: Bool = false) async throws -> (records: [String: CKRecord], cursor: String) {
        var records: [String: CKRecord] = [:]
        var token: CKServerChangeToken?
        if let cursor, let data = Data(base64Encoded: cursor) {
            token = try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
        }
        while true {
            try Task.checkCancellation()
            do {
                let batch = try await db.recordZoneChanges(inZoneWith: zone.zoneID, since: token)
                for removed in batch.deletions {
                    guard allowRemovals, removed.recordID.recordName != "Manifest" else { throw VaultFailure.damaged }
                    records.removeValue(forKey: removed.recordID.recordName)
                }
                for (id, result) in batch.modificationResultsByID where id.recordName != "Manifest" {
                    records[id.recordName] = try result.get().record
                }
                if !batch.moreComing {
                    let data = try NSKeyedArchiver.archivedData(withRootObject: batch.changeToken,
                                                               requiringSecureCoding: true)
                    return (records, data.base64EncodedString())
                }
                token = batch.changeToken
            } catch let error as CKError where error.code == .changeTokenExpired && cursor != nil {
                return try await delta(since: nil, allowRemovals: allowRemovals)
            }
        }
    }

    func exchange(owner expected: String, replica: String, cursor: String?,
                  changes: [[String: String]]) async throws -> [String: Any] {
        let cipher = try await open(owner: expected, replica: replica)
        let delta = try await delta(since: cursor)
        var records = delta.records

        // Updating a record requires its CloudKit system fields. Fetch only
        // edited IDs that did not already arrive in the zone change stream.
        let missing = changes.compactMap { change -> CKRecord.ID? in
            guard let id = change["id"], let revision = change["revision"],
                  !revision.isEmpty, records[id] == nil else { return nil }
            return CKRecord.ID(recordName: id, zoneID: zone.zoneID)
        }
        for start in stride(from: 0, to: missing.count, by: 100) {
            try Task.checkCancellation()
            let ids = Array(missing[start..<min(start + 100, missing.count)])
            for (id, result) in try await db.records(for: ids) { records[id.recordName] = try result.get() }
        }

        var values: [String: String] = [:]
        for (id, record) in records {
            try Task.checkCancellation()
            guard let encrypted = record["sealed"] as? Data else { throw VaultFailure.damaged }
            values[id] = try cipher.open(encrypted, id: id)
        }
        var updates: [CKRecord] = []
        for change in changes {
            guard let id = change["id"], let base = change["revision"], let body = change["body"] else {
                throw VaultFailure.damaged
            }
            // Different base revision: send both versions to the user. An
            // identical retried write is acknowledged without another upload.
            if (records[id]?.recordChangeTag ?? "") != base || values[id] == body { continue }
            let record = records[id] ?? CKRecord(recordType: "VaultItem",
                recordID: CKRecord.ID(recordName: id, zoneID: zone.zoneID))
            record["sealed"] = try cipher.seal(body, id: id)
            updates.append(record)
            values[id] = body
        }
        for start in stride(from: 0, to: updates.count, by: 100) {
            try await verifyOwner(expected)
            let save = Array(updates[start..<min(start + 100, updates.count)])
            let result = try await db.modifyRecords(saving: save, deleting: [], savePolicy: .ifServerRecordUnchanged)
            for (id, outcome) in result.saveResults { records[id.recordName] = try outcome.get() }
        }
        try await verifyOwner(expected)
        let items = try records.map { id, record in
            guard let tag = record.recordChangeTag, let body = values[id] else { throw VaultFailure.damaged }
            return ["id": id, "body": body, "revision": tag]
        }
        return ["cursor": delta.cursor, "records": items]
    }
}
