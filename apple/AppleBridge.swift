import AuthenticationServices
import CloudKit
import Foundation
import LocalAuthentication
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

@MainActor
final class AppleBridge {
    private let channel: FlutterMethodChannel
    private var exchange: Task<Void, Never>?

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "odroe.ootp.authenticator/vault", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(accountChanged),
                                               name: .CKAccountChanged, object: nil)
        #if os(macOS)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(lock),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(lock),
            name: NSWorkspace.willSleepNotification, object: nil)
        #else
        NotificationCenter.default.addObserver(self, selector: #selector(lock),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        #endif
    }

    @objc private func accountChanged() {
        exchange?.cancel()
        channel.invokeMethod("accountChanged", arguments: nil)
    }

    @objc private func lock() {
        exchange?.cancel()
        channel.invokeMethod("lock", arguments: nil)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        if call.method == "cancelSync" {
            exchange?.cancel()
            result(nil)
            return
        }
        let task = Task {
            do {
                switch call.method {
                case "configuration":
                    var values = ["path": try SharedVault.directory().path]
                    if SharedVault.connected { values["group"] = try SharedVault.group() }
                    result(values)
                case "copy":
                    guard let value = call.arguments as? String else { throw VaultFailure.unsupported }
                    try copy(value)
                    result(nil)
                case "passkeys":
                    result(try Passkey.all().map { ["id": $0.id, "domain": $0.domain, "username": $0.username] })
                case "deletePasskey":
                    guard let id = call.arguments as? String,
                          let item = try Passkey.all().first(where: { $0.id == id }),
                          try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                              localizedReason: "Delete the passkey for \(item.domain)") else { throw VaultFailure.cancelled }
                    try item.remove()
                    result(nil)
                case "enroll" where SharedVault.connected:
                    result(try await CloudVault().enroll())
                case "sync" where SharedVault.connected:
                    guard let data = call.arguments as? [String: Any], let owner = data["owner"] as? String,
                          let replica = data["replica"] as? String, let changes = data["changes"] as? [[String: String]]
                    else { throw VaultFailure.damaged }
                    result(try await CloudVault().exchange(owner: owner, replica: replica, changes: changes))
                default: result(FlutterMethodNotImplemented)
                }
            } catch {
                let code: String
                switch error {
                case VaultFailure.accountChanged: code = "accountChanged"
                case VaultFailure.missingSyncKey: code = "missingSyncKey"
                case VaultFailure.cancelled: code = "cancelled"
                case let e as CKError where e.code == .notAuthenticated: code = "signedOut"
                case let e as CKError where e.code == .networkUnavailable || e.code == .networkFailure: code = "offline"
                default: code = "unavailable"
                }
                result(FlutterError(code: code, message: nil, details: nil))
            }
        }
        if call.method == "sync" || call.method == "enroll" { exchange = task }
    }

    private func copy(_ value: String) throws {
        #if os(macOS)
        let board = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]) else { throw VaultFailure.unavailable }
        let generation = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            if board.changeCount == generation { board.clearContents() }
        }
        #else
        UIPasteboard.general.setItems([["public.utf8-plain-text": value]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(30)])
        #endif
    }
}
