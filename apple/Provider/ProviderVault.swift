import CryptoKit
import Foundation
import Security
import SQLCipher

/// A picker never keeps a connection or a database key while waiting for
/// confirmation. Only the selected password change reopens the file writable.
struct ProviderVault {
    let file: URL
    let key: String

    static func shared() throws -> ProviderVault {
        var query = try SharedVault.keychainQuery(service: SharedVault.service)
        query[kSecAttrAccount as String] = "databaseKey"
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            throw VaultFailure.unavailable
        }
        let file = try SharedVault.directory().appendingPathComponent("vault.db")
        return ProviderVault(file: file, key: key)
    }

    func matching(_ sites: Set<LoginSite>) throws -> [Login] {
        guard !sites.isEmpty else { return [] }
        return try withDatabase { db in
            var matches: [Login] = []
            try db.run("""
                SELECT json_extract(record, '$.website'), record
                FROM accounts ORDER BY position, rowid
                """) { row in
                guard let site = LoginSite(url: try row.text(0)), sites.contains(site) else { return }
                matches.append(try row.login())
            }
            return matches
        }
    }

    struct PasswordChange {
        let site: LoginSite
        let user: String
        let password: String
    }

    struct Target: Equatable {
        let key: String
        let issuer: String
        let fingerprint: SHA256.Digest
        let deviceOnly: Bool
    }

    func target(for change: PasswordChange) throws -> Target? {
        try withDatabase { try $0.target(for: change) }
    }

    func save(_ change: PasswordChange, replacing expected: Target?) throws {
        try withDatabase(writable: true) { db in
            guard try db.target(for: change) == expected else { throw VaultFailure.loginChanged }
            let id: String
            if let expected {
                id = expected.key
                try db.run("UPDATE accounts SET record = json_set(record, '$.password', ?) WHERE account_key = ?",
                           [change.password, id])
                if expected.deviceOnly { return }
            } else {
                id = UUID().uuidString
                try db.run("""
                    INSERT INTO accounts (account_key, record, position)
                    VALUES (?, json_object('v', 1, 'issuer', ?, 'name', NULLIF(?, ''), 'website', ?,
                                           'password', ?, 'notes', '', 'recoveryCodes', json_array(),
                                           'favorite', json('false')),
                            (SELECT COALESCE(MAX(position), -1) + 1 FROM accounts))
                    """, [id, change.site.address, change.user, change.site.website, change.password])
            }
            try db.run("""
                INSERT INTO changes (account_key, remote_id, pending) VALUES (?, ?, 1)
                ON CONFLICT(account_key) DO UPDATE SET pending = 1
                """, [id, UUID().uuidString])
        }
    }

    private func withDatabase<T>(writable: Bool = false, _ body: (Database) throws -> T) throws -> T {
        guard key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
            throw VaultFailure.damaged
        }
        var handle: OpaquePointer?
        defer { sqlite3_close_v2(handle) }
        let flags = writable ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY
        guard sqlite3_open_v2(file.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            throw VaultFailure.unavailable
        }
        let db = Database(handle: handle)
        guard try db.scalar("PRAGMA cipher_version") != nil else { throw VaultFailure.unavailable }
        try db.run("PRAGMA key = \"x'\(key)'\"")
        try db.run("PRAGMA busy_timeout = 3000")
        try db.run("PRAGMA temp_store = MEMORY")
        guard try db.scalar("PRAGMA user_version") == "1" else { throw VaultFailure.damaged }
        if !writable { return try body(db) }
        try db.run("PRAGMA synchronous = FULL")
        try db.run("BEGIN IMMEDIATE")
        do {
            let result = try body(db)
            try db.run("COMMIT")
            return result
        } catch {
            try? db.run("ROLLBACK")
            throw error
        }
    }
}

private struct Database {
    let handle: OpaquePointer

    /// Match the submitted username byte-for-byte. Historical labels are not
    /// unique, so ambiguous saves must be resolved in the main app.
    func target(for change: ProviderVault.PasswordChange) throws -> ProviderVault.Target? {
        guard !change.password.isEmpty else { throw VaultFailure.unsupported }
        var match: ProviderVault.Target?
        var occupied = false
        try run("""
            SELECT account_key, record FROM accounts
            WHERE COALESCE(json_extract(record, '$.name'), '') = ?
            """, [change.user]) { row in
            let login = try row.login()
            if login.issuer == change.site.address { occupied = true }
            guard login.site == change.site else { return }
            guard match == nil else { throw VaultFailure.ambiguousLogin }
            match = ProviderVault.Target(key: try row.text(0), issuer: login.issuer,
                                         fingerprint: SHA256.hash(data: try row.data(1)),
                                         deviceOnly: login.otp?.type == "HOTP")
        }
        if occupied && match == nil { throw VaultFailure.ambiguousLogin }
        return match
    }

    func scalar(_ sql: String) throws -> String? {
        var value: String?
        try run(sql) { value = try $0.text(0) }
        return value
    }

    func run(_ sql: String, _ bindings: [String] = [], read: (Row) throws -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw VaultFailure.damaged
        }
        for (index, value) in bindings.enumerated() {
            let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, Int32(index + 1), value, Int32(value.utf8.count), copy) == SQLITE_OK
            else { throw VaultFailure.unavailable }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try read(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw VaultFailure.unavailable
            }
        }
    }
}

private struct Row {
    let statement: OpaquePointer

    func data(_ column: Int32) throws -> Data {
        let count = Int(sqlite3_column_bytes(statement, column))
        if count == 0 { return Data() }
        guard let bytes = sqlite3_column_blob(statement, column) else { throw VaultFailure.damaged }
        return Data(bytes: bytes, count: count)
    }

    func text(_ column: Int32) throws -> String {
        String(decoding: try data(column), as: UTF8.self)
    }

    func login() throws -> Login {
        let item = try JSONDecoder().decode(Login.self, from: data(1))
        guard item.v == 1 else { throw VaultFailure.unsupported }
        return item
    }
}
