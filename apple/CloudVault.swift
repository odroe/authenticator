import CloudKit
import CryptoKit
import Foundation
import Security

/// Only the opt-in CloudKit replica uses this key. Envelopes are bound to
/// the private database owner, replica and opaque item ID.
struct CloudVault {
    let container = CKContainer(identifier: "iCloud.odroe.ootp.authenticator")
    private let zone = CKRecordZone(zoneName: "CredentialsV1")
    private var db: CKDatabase { container.privateCloudDatabase }

    func owner() async throws -> String {
        let id = try await container.userRecordID()
        return Data(SHA256.hash(data: Data(id.recordName.utf8))).base64EncodedString()
    }

    private func key(owner: String, replica: String, create: Bool) throws -> SymmetricKey {
        var query = try SharedVault.keychainQuery(service: "odroe.ootp.authenticator.replica")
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

    /// A single create-only record elects the replica key. Simultaneous
    /// enrollments cannot silently start two independent histories.
    func enroll() async throws -> [String: String] {
        let owner = try await owner()
        do {
            _ = try await db.recordZone(for: zone.zoneID)
        } catch let error as CKError where [.zoneNotFound, .unknownItem].contains(error.code) {
            _ = try await db.save(zone)
        }
        let id = CKRecord.ID(recordName: "Manifest", zoneID: zone.zoneID)
        let manifest: CKRecord
        do {
            manifest = try await db.record(for: id)
        } catch let error as CKError where error.code == .unknownItem {
            let replica = UUID().uuidString
            let key = try key(owner: owner, replica: replica, create: true)
            let initial = CKRecord(recordType: "VaultManifest", recordID: id)
            initial["replica"] = replica
            initial["proof"] = Data(HMAC<SHA256>.authenticationCode(for: Data((owner + replica).utf8), using: key))
            manifest = try await db.save(initial)
        }
        guard let replica = manifest["replica"] as? String else { throw VaultFailure.damaged }
        _ = try checkedKey(manifest, owner: owner, replica: replica)
        return ["owner": owner, "replica": replica]
    }

    private func checkedKey(_ record: CKRecord, owner: String, replica: String) throws -> SymmetricKey {
        let key = try key(owner: owner, replica: replica, create: false)
        guard record["replica"] as? String == replica, let proof = record["proof"] as? Data,
              HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data((owner + replica).utf8),
                                                       using: key) else { throw VaultFailure.missingSyncKey }
        return key
    }

    func exchange(owner expected: String, replica: String, changes: [[String: String]]) async throws -> [[String: String]] {
        guard try await owner() == expected else { throw VaultFailure.accountChanged }
        let manifest = try await db.record(for: CKRecord.ID(recordName: "Manifest", zoneID: zone.zoneID))
        let key = try checkedKey(manifest, owner: expected, replica: replica)
        var records: [String: CKRecord] = [:]
        var cursor: CKServerChangeToken?
        repeat {
            try Task.checkCancellation()
            let batch = try await db.recordZoneChanges(inZoneWith: zone.zoneID, since: cursor)
            guard batch.deletions.isEmpty else { throw VaultFailure.damaged }
            for (id, result) in batch.modificationResultsByID where id.recordName != "Manifest" {
                records[id.recordName] = try result.get().record
            }
            cursor = batch.moreComing ? batch.changeToken : nil
        } while cursor != nil

        func context(_ id: String) -> Data { Data("vault/1/\(expected)/\(replica)/\(id)".utf8) }
        var values: [String: String] = [:]
        for (id, record) in records {
            guard let encrypted = record["sealed"] as? Data else { throw VaultFailure.damaged }
            let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: key,
                                         authenticating: context(id))
            guard let body = String(data: plain, encoding: .utf8) else { throw VaultFailure.damaged }
            values[id] = body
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
            record["sealed"] = try AES.GCM.seal(Data(body.utf8), using: key, authenticating: context(id)).combined
            updates.append(record)
            values[id] = body
        }
        for start in stride(from: 0, to: updates.count, by: 100) {
            try Task.checkCancellation()
            guard try await owner() == expected else { throw VaultFailure.accountChanged }
            let save = Array(updates[start..<min(start + 100, updates.count)])
            let result = try await db.modifyRecords(saving: save, deleting: [], savePolicy: .ifServerRecordUnchanged)
            for (id, outcome) in result.saveResults { records[id.recordName] = try outcome.get() }
        }
        guard try await owner() == expected else { throw VaultFailure.accountChanged }
        return try records.map { id, record in
            guard let tag = record.recordChangeTag, let body = values[id] else { throw VaultFailure.damaged }
            return ["id": id, "body": body, "revision": tag]
        }
    }
}
