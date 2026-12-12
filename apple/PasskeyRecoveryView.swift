import CloudKit
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

/// Neither file passwords nor decrypted keys cross the Flutter channel.
struct PasskeyRecoveryView: View {
    let close: (Bool) -> Void

    @State private var source = Passkey.Backup.iCloud
    @State private var showingFiles = false
    @State private var file: URL?
    @State private var password = ""
    @State private var archive: PasskeyArchive?
    @State private var backups: [PasskeyCloud.Entry]?
    @State private var selected: PasskeyCloud.Entry?
    @State private var installed = Set<String>()
    @State private var confirmingRemoval = false
    @State private var error: LocalizedStringKey?
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Restore passkey").font(.headline)
                Spacer()
                Button("Cancel") {
                    work?.cancel()
                    close(false)
                }.keyboardShortcut(.cancelAction)
            }
            Picker("Recovery method", selection: $source) {
                Text("iCloud").tag(Passkey.Backup.iCloud)
                Text("Encrypted file").tag(Passkey.Backup.file)
            }
            .pickerStyle(.segmented).disabled(work != nil)
            .onChange(of: source) { _ in
                password = ""
                archive = nil
                selected = nil
                error = nil
                backups = nil
            }
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "person.badge.key.fill").font(.largeTitle)
                        .foregroundStyle(.tint).accessibilityHidden(true)
                    if let descriptor = selected?.descriptor ?? archive?.descriptor {
                        review(descriptor)
                    } else if source == .iCloud {
                        cloud
                    } else {
                        document
                    }
                    if let error { Text(error).foregroundColor(.red).font(.callout) }
                    if work != nil { ProgressView() }
                }
                .multilineTextAlignment(.center).padding(.vertical, 12)
                .frame(maxWidth: 410).disabled(work != nil)
            }
        }
        .padding(20)
        .tint(Color(red: 0.32, green: 0.27, blue: 0.85))
        .interactiveDismissDisabled()
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.data]) { result in
            password = ""
            archive = nil
            error = nil
            file = try? result.get()
            if file == nil { error = "Could not read this file." }
        }
        .onDisappear { work?.cancel() }
    }

    @ViewBuilder private var document: some View {
        Text("Choose the encrypted .oapasskey file saved during registration. You will need the password you set for it.")
        if let file {
            Label(file.lastPathComponent, systemImage: "doc.fill").font(.callout)
            SecureField("File password", text: $password)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit { unlock(file) }
            action("Review passkey") { unlock(file) }.disabled(password.isEmpty)
            Button("Choose another file") { showingFiles = true }
        } else {
            action("Choose file") { showingFiles = true }
        }
    }

    @ViewBuilder private var cloud: some View {
        if let backups {
            if backups.isEmpty { Text("No passkey backups in this iCloud account.") }
            ForEach(backups) { entry in
                Button {
                    selected = entry
                    error = nil
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(entry.descriptor.domain).bold()
                            Text(entry.descriptor.username).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if installed.contains(entry.descriptor.id) {
                            Image(systemName: "checkmark.circle").accessibilityLabel("On this device")
                        }
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
            }
        } else {
            Text("Use the same Apple Account and iCloud Keychain to view encrypted passkey backups. Your vault sync setting stays unchanged.")
        }
        action("View iCloud backups") {
            run {
                try await verify(String(localized: "View iCloud backups"))
                installed = Set(try Passkey.all().map(\.id))
                backups = try await PasskeyCloud().list()
            }
        }
    }

    @ViewBuilder private func review(_ descriptor: Passkey) -> some View {
        Text(descriptor.domain).font(.title2.bold())
        Text(descriptor.username).foregroundStyle(.secondary)
        if installed.contains(descriptor.id) {
            Text("This passkey is already on this device.")
        } else {
            Text("Check the website and username. Verify your identity to add this passkey to this device.")
            action("Verify and restore") {
                run {
                    try await verify(String(localized: "Restore passkey") + " · " + descriptor.domain)
                    let item: PasskeyArchive
                    if let selected { item = try await PasskeyCloud().recover(selected) }
                    else if let archive { item = archive }
                    else { throw VaultFailure.cancelled }
                    try Task.checkCancellation()
                    var passkey = item.descriptor
                    passkey.backup = source
                    try await passkey.store(item.key)
                    close(true)
                }
            }
        }
        if let selected {
            Button("All backups") { self.selected = nil; error = nil }
            if !installed.contains(descriptor.id) {
                Button("Delete iCloud copy", role: .destructive) { confirmingRemoval = true }
                    .confirmationDialog("Delete this iCloud copy?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                        Button("Delete iCloud copy", role: .destructive) {
                            run {
                                try await verify(String(localized: "Delete iCloud copy") + " · " + descriptor.domain)
                                try await PasskeyCloud().remove(selected)
                                backups?.removeAll { $0.id == selected.id }
                                self.selected = nil
                            }
                        }
                    } message: {
                        Text("Recovery from this copy will no longer be possible. Other devices and the website registration remain. Revoke access on the website if needed.")
                    }
            }
        } else {
            Button("Choose another file") { showingFiles = true }
        }
    }

    private func action(_ title: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
    }

    private func verify(_ reason: String) async throws {
        guard try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        else { throw VaultFailure.cancelled }
        try Task.checkCancellation()
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        error = nil
        work = Task {
            defer { work = nil }
            do { try await operation() }
            catch is CancellationError { return }
            catch VaultFailure.cancelled { return }
            catch VaultFailure.duplicate { error = "This passkey is already on this device." }
            catch VaultFailure.missingSyncKey { error = "Check iCloud Keychain on a trusted device." }
            catch VaultFailure.accountChanged { close(false) }
            catch is CKError { error = "Unable to access iCloud. Check your Apple Account and network." }
            catch is LAError { error = "Verify your identity and try again." }
            catch { self.error = "Could not use this backup. Check the file or iCloud account." }
        }
    }

    private func unlock(_ url: URL) {
        guard !password.isEmpty else { return }
        run {
            do {
                let item = try await Task.detached(priority: .userInitiated) { [password] in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    guard let data = try handle.read(upToCount: PasskeyArchive.fileLimit + 1) else {
                        throw VaultFailure.damaged
                    }
                    return try PasskeyArchive(file: data, password: password)
                }.value
                try Task.checkCancellation()
                password = ""
                installed = Set(try Passkey.all().map(\.id))
                archive = item
            } catch {
                self.error = "Check the file and password, then try again."
            }
        }
    }
}
