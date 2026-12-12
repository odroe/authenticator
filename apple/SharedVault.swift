import Foundation
import LocalAuthentication
import Security

enum VaultFailure: Error {
    case unavailable, damaged, unsupported, duplicate, cancelled, accountChanged, missingSyncKey
    case ambiguousLogin, loginChanged
}

enum SharedVault {
    static let service = "odroe.ootp.authenticator.vault"
    static let connected = Bundle.main.object(forInfoDictionaryKey: "VaultServices") as? String == "Connected"

    @discardableResult
    static func verifyUser(_ reason: String) async throws -> LAContext {
        let context = LAContext()
        do {
            let verified = try await withTaskCancellationHandler {
                try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            } onCancel: {
                context.invalidate()
            }
            try Task.checkCancellation()
            guard verified else { throw VaultFailure.cancelled }
            return context
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            throw VaultFailure.cancelled
        }
    }

    static func group() throws -> String {
        guard connected,
              let value = Bundle.main.object(forInfoDictionaryKey: "VaultKeychainGroup") as? String,
              value.hasSuffix(".odroe.ootp.authenticator") else {
            throw VaultFailure.unavailable
        }
        return value
    }

    static func directory(shared: Bool = connected) throws -> URL {
        let manager = FileManager.default
        let base: URL
        if shared {
            guard let url = manager.containerURL(
                forSecurityApplicationGroupIdentifier: "group.odroe.ootp.authenticator"
            ) else { throw VaultFailure.unavailable }
            base = url
        } else {
            base = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                   appropriateFor: nil, create: true)
        }
        var url = base.appendingPathComponent("Vault", isDirectory: true)
        try manager.createDirectory(at: url, withIntermediateDirectories: true)
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try url.setResourceValues(options)
        return url
    }

    static func keychainQuery(service: String) throws -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessGroup as String: try group(),
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false
        ]
    }
}
