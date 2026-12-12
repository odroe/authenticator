import CryptoKit
import Foundation
import Security
import SQLCipher

struct Login: Decodable {
    let v: Int
    let issuer: String
    let name: String?
    let password: String
    let website: String
    let otp: Token?

    var host: String? {
        guard let url = URL(string: website), url.scheme == "https", url.user == nil, url.password == nil else {
            return nil
        }
        return url.host?.lowercased()
    }

    var title: String { [issuer, name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • ") }

    /// Only the explicitly stored site can supply a credential. A service
    /// label, username or suffix shared by unrelated domains is not a match.
    static func matching(_ hosts: Set<String>) throws -> [Login] {
        guard !hosts.isEmpty else { return [] }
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
        return try read(file: file, key: key, hosts: hosts)
    }

    static func read(file: URL, key: String, hosts: Set<String>) throws -> [Login] {
        guard key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
            throw VaultFailure.damaged
        }
        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw VaultFailure.unavailable
        }
        var version: OpaquePointer?
        defer { sqlite3_finalize(version) }
        guard sqlite3_prepare_v2(db, "PRAGMA cipher_version", -1, &version, nil) == SQLITE_OK,
              sqlite3_step(version) == SQLITE_ROW,
              sqlite3_exec(db, "PRAGMA key = \"x'\(key)'\"", nil, nil, nil) == SQLITE_OK else {
            throw VaultFailure.unavailable
        }
        var select: OpaquePointer?
        defer { sqlite3_finalize(select) }
        guard sqlite3_prepare_v2(db, "SELECT record FROM accounts ORDER BY position", -1, &select, nil) == SQLITE_OK
        else { throw VaultFailure.damaged }
        var logins: [Login] = []
        while true {
            switch sqlite3_step(select) {
            case SQLITE_ROW:
                guard let bytes = sqlite3_column_blob(select, 0) else { throw VaultFailure.damaged }
                let record = Data(bytes: bytes, count: Int(sqlite3_column_bytes(select, 0)))
                let entry = try JSONDecoder().decode(Login.self, from: record)
                if entry.v == 1, let host = entry.host, hosts.contains(host) { logins.append(entry) }
            case SQLITE_DONE: return logins
            default: throw VaultFailure.damaged
            }
        }
    }
}

struct Token: Decodable {
    let type, format, algorithm, secret: String
    let period, digits: Int

    var canFill: Bool {
        type == "TOTP" && format == "decimal" && period > 0 && (6...8).contains(digits)
    }

    func code(at date: Date = Date()) throws -> String {
        guard canFill, date.timeIntervalSince1970 >= 0 else { throw VaultFailure.unsupported }
        var raw = Data()
        var buffer: UInt16 = 0, bits = 0
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        let unpadded = secret.uppercased().prefix(while: { $0 != "=" })
        guard ![1, 3, 6].contains(unpadded.count % 8),
              secret.dropFirst(unpadded.count).allSatisfy({ $0 == "=" }) else { throw VaultFailure.damaged }
        for byte in unpadded.utf8 {
            guard let n = alphabet.firstIndex(of: byte) else { throw VaultFailure.damaged }
            buffer = (buffer << 5) | UInt16(n)
            bits += 5
            if bits >= 8 {
                bits -= 8
                raw.append(UInt8(truncatingIfNeeded: buffer >> bits))
            }
        }
        guard !raw.isEmpty else { throw VaultFailure.damaged }
        let key = SymmetricKey(data: raw)
        var counter = UInt64(Int(date.timeIntervalSince1970) / period).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let digest: [UInt8]
        switch algorithm {
        case "sha1": digest = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case "sha256": digest = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case "sha512": digest = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        default: throw VaultFailure.unsupported
        }
        let start = Int(digest[digest.count - 1] & 15)
        let binary = digest[start..<(start + 4)].reduce(0) { ($0 << 8) | Int($1) } & 0x7fffffff
        return String(String(format: "%08d", binary % 100000000).suffix(digits))
    }
}
