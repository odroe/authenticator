import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import Security
#endif

private struct EncryptedDocument: FileDocument {
    static let type = UTType(filenameExtension: "oapasskey", conformingTo: .data) ?? .data
    static var readableContentTypes: [UTType] { [type] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { throw VaultFailure.unsupported }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct RegistrationView: View {
    let archive: PasskeyArchive
    let accent: Color
    let finish: @MainActor (Passkey.Backup) async throws -> Void

    // A Mac provider can be provisioned for AutoFill and local files while
    // only its containing application has access to the CloudKit container.
    private static let supportsCloud: Bool = {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let ids = SecTaskCopyValueForEntitlement(task,
                "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String] else { return false }
        return ids.contains("iCloud.odroe.ootp.authenticator")
        #else
        return SharedVault.connected
        #endif
    }()

    @State private var useCloud = Self.supportsCloud
    @State private var password = ""
    @State private var repeated = ""
    @State private var document: EncryptedDocument?
    @State private var exporting = false
    @State private var exported = false
    @State private var work: Task<Void, Never>?
    @State private var error: LocalizedStringKey?
    private var busy: Bool { work != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: exported ? "checkmark.shield.fill" : "person.badge.key.fill")
                    .font(.title).foregroundColor(accent)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(archive.descriptor.domain).font(.title2.bold())
                    Text(archive.descriptor.username).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center)
                if Self.supportsCloud && !exported {
                    Picker("Recovery method", selection: $useCloud) {
                        Text("iCloud").tag(true)
                        Text("Encrypted file").tag(false)
                    }
                    .pickerStyle(.segmented).disabled(busy)
                    .onChange(of: useCloud) { _ in
                        password = ""
                        repeated = ""
                        document = nil
                        error = nil
                    }
                }
                if useCloud {
                    Text("Save an encrypted copy of this passkey in your private iCloud. Its separate key uses iCloud Keychain. This does not turn on vault sync.")
                    Label("Enable iCloud Keychain on your trusted devices first. Keep another sign-in method.", systemImage: "lock.icloud")
                        .font(.callout).foregroundStyle(.secondary)
                    action("Save in iCloud and create") { register(.iCloud) }
                } else if exported {
                    Text("Can you access this file from another device? Keep its password separately. You need both to recover this passkey.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    action("Yes, create passkey") { register(.file) }
                    Button("Save to another location") { exporting = true }.disabled(busy)
                } else {
                    Text("Save an encrypted copy of this passkey in iCloud Drive or on another device. Choose a unique file password of at least 15 characters.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 12) {
                        SecureField("File password", text: $password)
                        SecureField("Repeat file password", text: $repeated)
                        if !repeated.isEmpty && password != repeated {
                            Text("Passwords do not match.").font(.footnote).foregroundColor(.red)
                        }
                    }
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .disabled(busy)
                    action("Save encrypted file", action: export)
                        .disabled(busy || password.count < 15 || password != repeated)
                }
                if let error {
                    Text(error).foregroundColor(.red).font(.callout)
                }
            }
            .frame(maxWidth: 410).padding(.vertical, 6)
        }
        .onDisappear { work?.cancel() }
        .fileExporter(isPresented: $exporting, document: document, contentType: EncryptedDocument.type,
                      defaultFilename: "Passkey-" + archive.descriptor.credentialID.prefix(5)
                        .map { String(format: "%02x", $0) }.joined()) { result in
            switch result {
            case .success:
                password = ""
                repeated = ""
                error = nil
                exported = true
            case .failure:
                error = "Could not save the file. Try a different location."
            }
        }
    }

    private func action(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if busy { ProgressView() } else { Text(title).font(.headline) }
            }.frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color(red: 0.32, green: 0.27, blue: 0.85))
        .controlSize(.large)
        .disabled(busy)
    }

    private func register(_ method: Passkey.Backup) {
        error = nil
        work = Task {
            defer { work = nil }
            if method == .iCloud {
                do {
                    try await PasskeyCloud().save(archive)
                } catch {
                    self.error = "iCloud backup could not be confirmed. Check your connection and iCloud Keychain or use an encrypted file."
                    return
                }
            }
            do {
                try Task.checkCancellation()
                try await finish(method)
            } catch {
                self.error = "Could not save this passkey on your device. Check the site before retrying."
            }
        }
    }

    private func export() {
        error = nil
        work = Task {
            defer { work = nil }
            do {
                let data = try await Task.detached(priority: .userInitiated) { [archive, password] in
                    try archive.file(password: password)
                }.value
                document = EncryptedDocument(data: data)
                exporting = true
            } catch {
                self.error = "Could not save the file. Try a different location."
            }
        }
    }
}
