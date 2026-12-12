import CloudKit
import CryptoKit
import Foundation

extension ReplicaCipher {
    // Keyed IDs make a retried save address the same object without exposing
    // the credential ID to the storage service.
    private func name(for passkey: Passkey) -> String {
        let input = Data("passkey-id/1/".utf8) + passkey.credentialID
        return "K" + HMAC<SHA256>.authenticationCode(for: input, using: key)
            .map { String(format: "%02x", $0) }.joined()
    }

    private func passkeyContext(_ id: String) -> Data {
        Data("passkey/1/\(owner)/\(replica)/\(id)".utf8)
    }

    func record(for archive: PasskeyArchive, in zone: CKRecordZone.ID) throws -> CKRecord {
        let name = name(for: archive.descriptor)
        let record = CKRecord(recordType: "VaultItem", recordID: CKRecord.ID(recordName: name, zoneID: zone))
        record["sealed"] = try archive.seal(using: key, context: passkeyContext(name))
        return record
    }

    func passkey(in record: CKRecord) throws -> PasskeyArchive {
        let id = record.recordID.recordName
        guard let data = record["sealed"] as? Data else { throw VaultFailure.damaged }
        let archive = try PasskeyArchive(opening: data, using: key, context: passkeyContext(id))
        guard name(for: archive.descriptor) == id else { throw VaultFailure.damaged }
        return archive
    }
}

/// One immutable record per passkey. Separate from account replication: no
/// login edits, automatic downloads, linked deletions or cross-vault keys.
struct PasskeyCloud {
    struct Entry: Identifiable {
        let id: CKRecord.ID
        let descriptor: Passkey
        fileprivate let owner: String
        fileprivate let replica: String
    }

    private let storage = CloudVault(zone: CKRecordZone(zoneName: "PasskeysV1"),
                                     keyService: "odroe.ootp.authenticator.passkey-backups")

    func save(_ archive: PasskeyArchive) async throws {
        let cipher = try await storage.open(create: true)
        let record = try cipher.record(for: archive, in: storage.zone.zoneID)
        try await storage.verifyOwner(cipher.owner)
        do {
            _ = try await storage.db.save(record)
        } catch let error as CKError where error.code == .serverRecordChanged {
            // The server may already have acknowledged this request before a
            // connection loss. Only a verified read of the same key can succeed.
        }
        let entry = Entry(id: record.recordID, descriptor: archive.descriptor,
                          owner: cipher.owner, replica: cipher.replica)
        _ = try await recover(entry)
    }

    func list() async throws -> [Entry] {
        let cipher: ReplicaCipher
        do {
            cipher = try await storage.open(create: false)
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone].contains(error.code) {
            return []
        }
        let records = try await storage.delta(since: nil, allowRemovals: true).records
        try await storage.verifyOwner(cipher.owner)
        return try records.values.map { record in
            let item = try cipher.passkey(in: record)
            return Entry(id: record.recordID, descriptor: item.descriptor,
                         owner: cipher.owner, replica: cipher.replica)
        }.sorted { ($0.descriptor.domain, $0.descriptor.username) < ($1.descriptor.domain, $1.descriptor.username) }
    }

    func recover(_ entry: Entry) async throws -> PasskeyArchive {
        let cipher = try await storage.open(create: false)
        guard cipher.owner == entry.owner, cipher.replica == entry.replica else {
            throw VaultFailure.accountChanged
        }
        let record = try await storage.db.record(for: entry.id)
        try await storage.verifyOwner(entry.owner)
        let archive = try cipher.passkey(in: record)
        guard archive.descriptor == entry.descriptor else { throw VaultFailure.damaged }
        return archive
    }

    func remove(_ entry: Entry) async throws {
        _ = try await recover(entry)
        try await storage.verifyOwner(entry.owner)
        _ = try await storage.db.deleteRecord(withID: entry.id)
    }
}
