import SwiftUI

struct SaveSummary {
    let username: String
    let service: String?
    let message: LocalizedStringKey
    let deviceOnly: Bool
}

struct Choice: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let icon: String
    let use: () throws -> Void
}

enum PickerContent {
    case choices([Choice])
    case save(Choice, SaveSummary)
    case register(PasskeyArchive, @MainActor (Passkey) async throws -> Void)

    var lifetime: UInt64 {
        if case .register = self { return 180 }
        return 60
    }
}

struct PickerView: View {
    let load: () async throws -> PickerContent
    let cancel: () -> Void
    @State private var content: PickerContent?
    @State private var message: LocalizedStringKey?
    @State private var query = ""
    @State private var completed = false
    @Environment(\.colorScheme) private var scheme

    private var accent: Color {
        scheme == .dark ? Color(red: 0.69, green: 0.66, blue: 1) : Color(red: 0.32, green: 0.27, blue: 0.85)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Open Authenticator", systemImage: "lock.shield.fill")
                    .font(.headline).foregroundColor(accent)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
            }
            if let message {
                notice(message, icon: "exclamationmark.shield")
            } else if let content {
                switch content {
                case .choices(let choices) where choices.isEmpty:
                    notice("No matching credential. Check the website and account in Open Authenticator.",
                           icon: "magnifyingglass")
                case .choices(let choices):
                    list(choices)
                case .save(let choice, let summary):
                    confirmation(choice, summary)
                case .register(let archive, let finish):
                    RegistrationView(archive: archive, accent: accent) { method in
                        guard !completed, self.content != nil else { return }
                        var passkey = archive.descriptor
                        passkey.backup = method
                        try await finish(passkey)
                        completed = true
                    }
                }
            } else {
                Spacer()
                ProgressView("Verifying your identity…")
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .task {
            do {
                let request = try await load()
                content = request
                try await Task.sleep(nanoseconds: request.lifetime * 1_000_000_000)
                if !completed {
                    content = nil
                    cancel()
                }
            }
            catch is CancellationError { return }
            catch VaultFailure.cancelled { cancel() }
            catch VaultFailure.duplicate { message = "A passkey for this account already exists." }
            catch VaultFailure.ambiguousLogin {
                message = "Check the website and username in Open Authenticator before saving this password."
            }
            catch VaultFailure.unsupported { message = "This request needs a different authentication method." }
            catch { message = "Cannot open your credentials. Check your device lock and open the app first." }
        }
    }

    private func notice(_ description: LocalizedStringKey, icon: String) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.largeTitle).foregroundColor(accent)
                    .accessibilityHidden(true)
                Text(description).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(.top, 24).frame(maxWidth: 380)
        }
    }

    private func confirmation(_ choice: Choice, _ summary: SaveSummary) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: choice.icon)
                    .font(.title2.bold()).foregroundColor(accent)
                    .frame(width: 58, height: 58)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text(choice.detail).font(.title2.bold()).textSelection(.enabled)
                    Text(summary.message).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 14) {
                    if let service = summary.service, service != choice.detail, !service.isEmpty {
                        Label(service, systemImage: "folder")
                        Divider()
                    }
                    Label(summary.username.isEmpty ? String(localized: "No username") : summary.username,
                          systemImage: "person.crop.circle")
                    if summary.deviceOnly {
                        Label("On this device only", systemImage: "lock").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 15))
                Button { use(choice) } label: {
                    Text(choice.title).font(.headline).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.32, green: 0.27, blue: 0.85))
                .controlSize(.large)
                .disabled(completed)
            }
            .frame(maxWidth: 410).padding(.vertical, 6)
        }
    }

    private func list(_ choices: [Choice]) -> some View {
        let filtered = choices.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                $0.detail.localizedCaseInsensitiveContains(query)
        }
        return VStack(spacing: 12) {
            if choices.count > 5 {
                TextField("Search accounts", text: $query).textFieldStyle(.roundedBorder)
            }
            if filtered.isEmpty {
                Text("No matching accounts.").foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(filtered) { choice in
                        Button { use(choice) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: choice.icon)
                                    .foregroundColor(accent).frame(width: 40, height: 40)
                                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(choice.title).bold()
                                    Text(choice.detail).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(14).contentShape(Rectangle())
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .buttonStyle(.plain).disabled(completed)
                    }
                }
            }
        }
    }

    private func use(_ choice: Choice) {
        completed = true
        do { try choice.use() }
        catch VaultFailure.loginChanged, VaultFailure.ambiguousLogin {
            message = "This login changed. Review it in Open Authenticator and try again."
        }
        catch { message = "Could not use this credential. Check the account and try again." }
    }
}
