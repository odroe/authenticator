import AuthenticationServices
import CryptoKit
import Foundation

/// Only an explicitly associated HTTPS site can supply credentials. Ignore
/// paths on a submitted form, but never persist query strings or user info.
struct LoginSite: Hashable {
    let address: String
    var website: String { "https://" + address }

    init?(_ services: [ASCredentialServiceIdentifier]) {
        // AuthenticationServices lists the most specific service first.
        // Broader domain suggestions must never grant a second origin access.
        guard let primary = services.first else { return nil }
        switch primary.type {
        case .domain: self.init(domain: primary.identifier)
        case .URL: self.init(url: primary.identifier)
        default: return nil
        }
    }

    init?(url: String) {
        guard let site = URL(string: url), site.scheme?.lowercased() == "https",
              site.user == nil, site.password == nil,
              let host = site.host?.lowercased(), !host.isEmpty else { return nil }
        if let port = site.port, port != 443 {
            address = "\(host):\(port)"
        } else {
            address = host
        }
    }

    init?(domain: String) {
        guard domain.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\?#@:")
            .union(.whitespacesAndNewlines)) == nil else { return nil }
        self.init(url: "https://" + domain)
    }
}

struct Login: Decodable {
    let v: Int
    let issuer: String
    let name: String?
    let password: String
    let website: String
    let otp: Token?

    var site: LoginSite? { LoginSite(url: website) }
    var title: String { [issuer, name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • ") }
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
