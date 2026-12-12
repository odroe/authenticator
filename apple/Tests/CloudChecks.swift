import CloudKit
import Foundation
import Security

/// Standalone, opt-in check. Never starts Flutter, opens a local vault or uses
/// the app's replica zone or Keychain service. Only a development export can run it.
@main
struct CloudChecks {
    struct CheckFailed: Error {
        let step: String
        init(_ step: String) { self.step = step }
    }

    static func main() async {
        do {
            guard let task = SecTaskCreateFromSelf(nil),
                  SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-environment" as CFString,
                                                 nil) as? String == "Development" else {
                throw CheckFailed("Expected a CloudKit Development signature.")
            }
            let arguments = Array(CommandLine.arguments.dropFirst())
            let id: UUID
            let cleanup = arguments.first == "--cleanup"
            if arguments == ["--test"] {
                id = UUID()
            } else if arguments.count == 2, cleanup || arguments.first == "--test",
                      let previous = UUID(uuidString: arguments[1]) {
                id = previous
            } else {
                throw CheckFailed("Use --test [UUID] or --cleanup UUID.")
            }
            let check = CloudChecks(zone: CKRecordZone(zoneName: "Check-" + id.uuidString),
                                    service: "odroe.ootp.authenticator.check." + id.uuidString)
            try await check.run(cleanupOnly: cleanup)
        } catch {
            // Never print CKError.userInfo, record contents or Apple Account identifiers.
            let failure = error as NSError
            var detail = "\(failure.domain) \(failure.code)"
            if let status = failure.userInfo["CKHTTPStatus"] as? NSNumber { detail += " HTTP \(status)" }
            print((error as? CheckFailed)?.step ?? "Failed: " + detail)
            exit(1)
        }
    }

    let zone: CKRecordZone
    let service: String
    var client: CloudVault { CloudVault(zone: zone, keyService: service) }

    private func exists(in db: CKDatabase) async throws -> Bool {
        do {
            _ = try await db.recordZone(for: zone.zoneID)
            return true
        } catch let error as CKError where [.zoneNotFound, .unknownItem, .userDeletedZone].contains(error.code) {
            return false
        }
    }

    private func cleanUp(in db: CKDatabase) async throws {
        var query = try SharedVault.keychainQuery(service: service)
        query[kSecAttrSynchronizable as String] = true
        let deletion = SecItemDelete(query as CFDictionary)
        let removed = [errSecSuccess, errSecItemNotFound].contains(deletion) &&
            SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound
        print(removed ? "Confirmed test key removal." : "Could not confirm test key removal.")
        if try await exists(in: db) {
            _ = try await db.deleteRecordZone(withID: zone.zoneID)
            if try await exists(in: db) { throw CheckFailed("Test zone still exists.") }
        }
        print("Confirmed test zone removal.")
        if !removed { throw CheckFailed("Retry test key cleanup.") }
    }

    func run(cleanupOnly: Bool) async throws {
        let first = client
        let db = first.container.privateCloudDatabase
        print("Development zone \(zone.zoneID.zoneName)")
        if cleanupOnly { return try await cleanUp(in: db) }
        guard try await first.container.accountStatus() == .available else {
            throw CheckFailed("No available iCloud account.")
        }
        print("Confirming the isolated zone is absent before writing anything.")
        if try await exists(in: db) {
            throw CheckFailed("This check already exists. Run --cleanup with its UUID.")
        }
        let result: Result<Void, Error>
        do {
            print("Enrolling two clients in the test zone.")
            try await exchange(first, client)
            result = .success(())
        } catch {
            result = .failure(error)
        }
        try await cleanUp(in: db)
        try result.get()
    }

    func exchange(_ a: CloudVault, _ b: CloudVault) async throws {
        let enrollment = try await a.enroll()
        guard try await b.enroll() == enrollment, let owner = enrollment["owner"],
              let replica = enrollment["replica"] else { throw CheckFailed("Enrollment mismatch.") }
        print("Two clients enrolled.")
        let id = UUID().uuidString
        func send(_ client: CloudVault, cursor: String? = nil, base: String = "", value: String? = nil)
            async throws -> (cursor: String, revision: String, body: String) {
            let updates = value.map { [["id": id, "revision": base, "body": $0]] } ?? []
            let delta = try await client.exchange(owner: owner, replica: replica, cursor: cursor, changes: updates)
            guard let next = delta["cursor"] as? String, let rows = delta["records"] as? [[String: String]],
                  rows.count == 1, let row = rows.first, row["id"] == id,
                  let tag = row["revision"], let body = row["body"] else { throw CheckFailed("Unexpected delta.") }
            return (next, tag, body)
        }
        let initial = try await send(a, value: "fixture 1")
        let received = try await send(b)
        guard received.revision == initial.revision, received.body == "fixture 1" else {
            throw CheckFailed("First download mismatch.")
        }
        let recordID = CKRecord.ID(recordName: id, zoneID: zone.zoneID)
        let saved = try await a.container.privateCloudDatabase.record(for: recordID)
        guard saved.allKeys() == ["sealed"], let ciphertext = saved["sealed"] as? Data,
              ciphertext != Data(initial.body.utf8) else { throw CheckFailed("Unexpected uploaded fields.") }

        let edit = try await send(b, cursor: received.cursor, base: received.revision, value: "fixture 2")
        let stale = try await send(a, cursor: initial.cursor, base: initial.revision, value: "offline")
        let retry = try await send(a, cursor: stale.cursor, base: edit.revision, value: "fixture 2")
        guard stale.body == "fixture 2", stale.revision == edit.revision, retry.revision == edit.revision else {
            throw CheckFailed("Stale write or duplicate retry changed the remote version.")
        }
        let removal = try await send(a, cursor: retry.cursor, base: retry.revision, value: "")
        let late = try await send(b, cursor: edit.cursor, base: edit.revision, value: "late edit")
        guard late.body.isEmpty, late.revision == removal.revision else {
            throw CheckFailed("Late edit revived a deletion.")
        }
        print("Verified sealed fields, change tokens, conflict handling, idempotent retry and tombstones.")
        // Only in this disposable zone, leave an encrypted item without
        // its verifier and make sure another client won't replace the key.
        let manifest = CKRecord.ID(recordName: "Manifest", zoneID: zone.zoneID)
        _ = try await a.db.deleteRecord(withID: manifest)
        do {
            _ = try await b.enroll()
            throw CheckFailed("An existing vault was reinitialized without its manifest.")
        } catch VaultFailure.missingSyncKey {
            print("Verified enrollment cannot replace a missing manifest in a populated zone.")
        }
    }
}
