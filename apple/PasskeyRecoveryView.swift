import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

/// File contents, password and decrypted key stay in the native process.
struct PasskeyRecoveryView: View {
    let close: (Bool) -> Void

    @State private var showingFiles = false
    @State private var file: URL?
    @State private var password = ""
    @State private var archive: PasskeyArchive?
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
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "person.badge.key.fill").font(.largeTitle)
                        .foregroundStyle(.tint).accessibilityHidden(true)
                    if let archive {
                        Text(archive.descriptor.domain).font(.title2.bold())
                        Text(archive.descriptor.username).foregroundStyle(.secondary)
                        Text("Check the website and username. Verify your identity to add this passkey to this device.")
                        action("Verify and restore") { save(archive) }
                    } else {
                        Text("Choose the encrypted .oapasskey file saved during registration. You will need the password you set for it.")
                        if let file {
                            Label(file.lastPathComponent, systemImage: "doc.fill").font(.callout)
                            SecureField("File password", text: $password)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.large)
                                .onSubmit { unlock(file) }
                            action("Review passkey") { unlock(file) }.disabled(password.isEmpty)
                        }
                    }
                    if file == nil {
                        action("Choose file") { showingFiles = true }
                    } else {
                        Button("Choose another file") { showingFiles = true }
                    }
                    if let error {
                        Text(error).foregroundColor(.red).font(.callout)
                    }
                }
                .multilineTextAlignment(.center).padding(.vertical, 16)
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

    private func action(_ title: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Group {
                if work == nil { Text(title).font(.headline) } else { ProgressView() }
            }.frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func unlock(_ url: URL) {
        guard work == nil, !password.isEmpty else { return }
        error = nil
        work = Task { [password] in
            defer { work = nil }
            do {
                let item = try await Task.detached(priority: .userInitiated) {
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
                self.password = ""
                if try Passkey.all().contains(where: { $0.id == item.descriptor.id }) {
                    self.error = "This passkey is already on this device."
                    file = nil
                } else {
                    archive = item
                }
            } catch {
                self.error = "Check the file and password, then try again."
            }
        }
    }

    private func save(_ item: PasskeyArchive) {
        error = nil
        work = Task {
            defer { work = nil }
            do {
                guard try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                    localizedReason: String(localized: "Restore passkey") + " · " + item.descriptor.domain)
                else { return }
                try Task.checkCancellation()
                var passkey = item.descriptor
                passkey.backup = .file
                try passkey.store(item.key)
                close(true)
            } catch VaultFailure.duplicate {
                error = "This passkey is already on this device."
            } catch {
                self.error = "Passkey not restored. Verify your identity and try again."
            }
        }
    }
}
