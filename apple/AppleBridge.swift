import AuthenticationServices
import CloudKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import Vision
#if os(macOS)
import FlutterMacOS
#else
import Flutter
import PhotosUI
#endif

@MainActor
final class AppleBridge: NSObject {
    private let channel: FlutterMethodChannel
    private var exchange: Task<Void, Never>?
    private var passkeyAction: Task<Void, Never>?
    private var finishRecovery: ((Bool) -> Void)?
    #if os(iOS)
    private var pickerResult: CheckedContinuation<Data?, Error>?
    #endif

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "odroe.ootp.authenticator/vault", binaryMessenger: messenger)
        super.init()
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
        NotificationCenter.default.addObserver(self, selector: #selector(closeRecovery),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(lock),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        #endif
    }

    @objc private func accountChanged() {
        closeRecovery()
        exchange?.cancel()
        channel.invokeMethod("accountChanged", arguments: nil)
    }

    @objc private func lock() {
        closeRecovery()
        exchange?.cancel()
        channel.invokeMethod("lock", arguments: nil)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "cancelSync":
            exchange?.cancel()
            result(nil)
            return
        case "closePasskeySession":
            closeRecovery()
            result(nil)
            return
        default: break
        }
        let task = Task {
            do {
                try Task.checkCancellation()
                switch call.method {
                case "configuration":
                    var values = ["path": try SharedVault.directory().path]
                    if SharedVault.connected {
                        values["privatePath"] = try SharedVault.directory(shared: false).path
                        values["group"] = try SharedVault.group()
                        if #available(iOS 17, macOS 14, *) { values["passkeys"] = "available" }
                    }
                    result(values)
                case "autoFillSettings" where SharedVault.connected:
                    guard #available(iOS 17, macOS 14, *) else { throw VaultFailure.unsupported }
                    try await ASSettingsHelper.openCredentialProviderAppSettings()
                    result(nil)
                case "autoFillStatus" where SharedVault.connected:
                    guard #available(iOS 17, macOS 14, *) else { throw VaultFailure.unsupported }
                    let action = call.arguments as? String
                    var enabled: Bool?
                    if action == "enable", #available(iOS 18, macOS 15, *) {
                        enabled = await ASSettingsHelper.requestToTurnOnCredentialProviderExtension()
                    }
                    var status = try await Passkey.autoFillStatus(refresh: action == "refresh")
                    if #available(iOS 18, macOS 15, *) { status["canRequest"] = enabled == nil }
                    status["enabled"] = enabled
                    result(status)
                case "copy":
                    guard let value = call.arguments as? String else { throw VaultFailure.unsupported }
                    try copy(value)
                    result(nil)
                case "readQR":
                    guard let data = try await pickImage() else { result(nil); return }
                    result(try await Task.detached(priority: .userInitiated) {
                        let request = VNDetectBarcodesRequest()
                        request.symbologies = [.qr]
                        try VNImageRequestHandler(data: data).perform([request])
                        let codes = request.results?.compactMap(\.payloadStringValue) ?? []
                        guard codes.count == 1 else { throw VaultFailure.unsupported }
                        return codes[0]
                    }.value)
                case "passkeys":
                    result(try Passkey.all().map {
                        ["id": $0.id, "domain": $0.domain, "username": $0.username,
                         "backup": $0.backup?.rawValue ?? "legacy"]
                    })
                case "restorePasskey" where SharedVault.connected:
                    guard #available(iOS 17, macOS 14, *) else { throw VaultFailure.unsupported }
                    try restore(result)
                case "deletePasskey", "backupPasskey":
                    let save = call.method == "backupPasskey"
                    let reason = save ? String(localized: "Save iCloud copy") : String(localized: "Delete passkey")
                    guard let id = call.arguments as? String,
                          let item = try Passkey.all().first(where: { $0.id == id })
                    else { throw VaultFailure.cancelled }
                    let context = try await SharedVault.verifyUser(reason + " · " + item.domain)
                    if save {
                        guard item.backup == .file else { throw VaultFailure.unsupported }
                        let archive = try PasskeyArchive(local: item, context: context)
                        try await PasskeyCloud().save(archive)
                    } else {
                        try await item.remove()
                    }
                    result(nil)
                case "enroll" where SharedVault.connected:
                    result(try await CloudVault().enroll())
                case "sync" where SharedVault.connected:
                    guard let data = call.arguments as? [String: Any], let owner = data["owner"] as? String,
                          let replica = data["replica"] as? String, let changes = data["changes"] as? [[String: String]]
                    else { throw VaultFailure.damaged }
                    result(try await CloudVault().exchange(owner: owner, replica: replica,
                        cursor: data["cursor"] as? String, changes: changes))
                default: result(FlutterMethodNotImplemented)
                }
            } catch {
                let code: String
                switch error {
                case VaultFailure.accountChanged: code = "accountChanged"
                case VaultFailure.missingSyncKey: code = "missingSyncKey"
                case VaultFailure.cancelled: code = "cancelled"
                case let cloud as CKError:
                    switch cloud.code {
                    case .notAuthenticated: code = "signedOut"
                    case .networkUnavailable, .networkFailure: code = "offline"
                    case .permissionFailure, .managedAccountRestricted: code = "restricted"
                    case .quotaExceeded: code = "quota"
                    case .serviceUnavailable, .serverRejectedRequest, .accountTemporarilyUnavailable,
                         .zoneBusy, .requestRateLimited: code = "serviceUnavailable"
                    default: code = "unavailable"
                    }
                default: code = "unavailable"
                }
                result(FlutterError(code: code, message: nil, details: (error as? CKError)?.retryAfterSeconds))
            }
        }
        if call.method == "sync" || call.method == "enroll" { exchange = task }
        if ["backupPasskey", "deletePasskey", "restorePasskey"].contains(call.method) {
            passkeyAction?.cancel()
            passkeyAction = task
        }
    }

    @objc private func closeRecovery() {
        passkeyAction?.cancel()
        finishRecovery?(false)
    }

    #if os(iOS)
    private func presenter() throws -> UIViewController {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
              root.presentedViewController == nil else { throw VaultFailure.unavailable }
        return root
    }
    #endif

    private func restore(_ result: @escaping FlutterResult) throws {
        guard finishRecovery == nil else { throw VaultFailure.unavailable }
        let view = PasskeyRecoveryView { [weak self] saved in self?.finishRecovery?(saved) }
        #if os(macOS)
        guard let root = NSApp.keyWindow?.contentViewController else { throw VaultFailure.unavailable }
        let host = NSHostingController(rootView: view.frame(width: 410, height: 420))
        finishRecovery = { [weak self, weak host, weak root] saved in
            self?.finishRecovery = nil
            if let host { root?.dismiss(host) }
            result(saved)
        }
        root.presentAsSheet(host)
        #else
        let root = try presenter()
        let host = UIHostingController(rootView: view)
        host.modalPresentationStyle = .formSheet
        host.isModalInPresentation = true
        finishRecovery = { [weak self, weak root] saved in
            self?.finishRecovery = nil
            root?.dismiss(animated: true) { result(saved) }
        }
        root.present(host, animated: true)
        #endif
    }

    private func pickImage() async throws -> Data? {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        guard await panel.begin() == .OK, let url = panel.url else { return nil }
        return try Data(contentsOf: url, options: .mappedIfSafe)
        #else
        let root = try presenter()
        guard pickerResult == nil else { throw VaultFailure.unavailable }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        return try await withCheckedThrowingContinuation { continuation in
            pickerResult = continuation
            root.present(picker, animated: true)
        }
        #endif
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

#if os(iOS)
extension AppleBridge: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        let reply = pickerResult
        pickerResult = nil
        guard let selected = results.first else { reply?.resume(returning: nil); return }
        selected.itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
            if let error { reply?.resume(throwing: error) }
            else { reply?.resume(returning: data) }
        }
    }
}
#endif
