import AuthenticationServices
import CryptoKit
import LocalAuthentication
import SwiftUI

private extension ASCredentialServiceIdentifier {
    var loginSite: LoginSite? {
        switch type {
        case .domain: return LoginSite(domain: identifier)
        case .URL: return LoginSite(url: identifier)
        default: return nil
        }
    }
}

private struct Choice: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let icon: String
    let use: () throws -> Void
}

private struct PickerView: View {
    let load: () async throws -> [Choice]
    let cancel: () -> Void
    @State private var choices: [Choice]?
    @State private var message: LocalizedStringKey?
    @State private var query = ""
    @State private var completed = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Open Authenticator", systemImage: "lock.shield.fill").font(.headline)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
            }
            if let message {
                Text(message).foregroundStyle(.secondary)
            } else if let choices {
                let filtered = choices.filter {
                    query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                        $0.detail.localizedCaseInsensitiveContains(query)
                }
                if choices.count > 5 {
                    TextField("Search accounts", text: $query).textFieldStyle(.roundedBorder)
                }
                if choices.isEmpty {
                    Text("No matching credential. Check the website and account in Open Authenticator.")
                        .foregroundStyle(.secondary)
                } else if filtered.isEmpty {
                    Text("No matching accounts.").foregroundStyle(.secondary)
                }
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { choice in
                            Button {
                                completed = true
                                do { try choice.use() }
                                catch VaultFailure.loginChanged, VaultFailure.ambiguousLogin {
                                    message = "This login changed. Review it in Open Authenticator and try again."
                                }
                                catch { message = "Could not use this credential. Check the account and try again." }
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: choice.icon).foregroundColor(.accentColor)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(choice.title).bold()
                                        Text(choice.detail).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .disabled(completed)
                        }
                    }
                }
            } else {
                ProgressView("Verifying your identity…")
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .task {
            do {
                choices = try await load()
                try await Task.sleep(nanoseconds: 60_000_000_000)
                if !completed {
                    choices = nil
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
}

final class CredentialProviderViewController: ASCredentialProviderViewController {
    // AuthenticationServices prepares the extension before putting it in the
    // foreground. Starting LocalAuthentication during preparation is rejected.
    private var prepared: PickerView?
    private var appeared = false

    #if os(iOS)
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
        showPicker()
    }
    #else
    override func viewDidAppear() {
        super.viewDidAppear()
        appeared = true
        showPicker()
    }
    #endif

    private func present(_ choices: @escaping (LAContext) throws -> [Choice]) {
        #if os(macOS)
        preferredContentSize = CGSize(width: 440, height: 360)
        #endif
        prepared = PickerView(load: {
            guard SharedVault.connected else { throw VaultFailure.unavailable }
            let context = LAContext()
            do {
                guard try await context.evaluatePolicy(.deviceOwnerAuthentication,
                    localizedReason: String(localized: "Unlock credentials in Open Authenticator"))
                else { throw VaultFailure.cancelled }
            } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
                throw VaultFailure.cancelled
            }
            try Task.checkCancellation()
            return try choices(context)
        }, cancel: { [weak self] in self?.fail(.userCanceled) })
        showPicker()
    }

    private func showPicker() {
        guard appeared, let picker = prepared else { return }
        prepared = nil
        #if os(iOS)
        let host = UIHostingController(rootView: picker)
        #else
        let host = NSHostingController(rootView: picker)
        #endif
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        #if os(iOS)
        host.didMove(toParent: self)
        #endif
    }

    private func fail(_ code: ASExtensionError.Code) {
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: code.rawValue))
    }

    private func logins(_ services: [ASCredentialServiceIdentifier], codes: Bool = false,
                        username: String? = nil) throws -> [Choice] {
        let sites = Set(services.compactMap(\.loginSite))
        guard !sites.isEmpty else { return [] }
        return try ProviderVault.shared().matching(sites).compactMap { item in
            guard username == nil || username == (item.name ?? ""), let host = item.site?.address else { return nil }
            if codes {
                guard #available(iOS 18, macOS 15, *), let token = item.otp, token.canFill else { return nil }
                return Choice(title: item.title, detail: String(localized: "Verification code") + " · " + host,
                              icon: "number.square") { [weak self] in
                    let credential = ASOneTimeCodeCredential(code: try token.code())
                    self?.extensionContext.completeOneTimeCodeRequest(using: credential, completionHandler: nil)
                }
            }
            guard !item.password.isEmpty else { return nil }
            return Choice(title: item.title, detail: String(localized: "Password") + " · " + host,
                          icon: "key.fill") { [weak self] in
                let credential = ASPasswordCredential(user: item.name ?? "", password: item.password)
                self?.extensionContext.completeRequest(withSelectedCredential: credential, completionHandler: nil)
            }
        }
    }

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        present { [weak self] _ in try self?.logins(serviceIdentifiers) ?? [] }
    }

    #if os(iOS)
    @available(iOS 26.2, *)
    override func performWithoutUserInteractionIfPossible(savePasswordRequest request: ASSavePasswordRequest) {
        // No automatic saves and no pending entry for an unsubmitted form.
        fail(request.event == .generatedPasswordFilled ? .failed : .userInteractionRequired)
    }

    @available(iOS 26.2, *)
    override func prepareInterface(for request: ASSavePasswordRequest) {
        guard request.event == .userInitiated || request.event == .formDidDisappear,
              let site = request.serviceIdentifier.loginSite else { return fail(.failed) }
        present { [weak self] _ in
            let change = ProviderVault.PasswordChange(site: site, user: request.credential.user,
                                                      password: request.credential.password)
            let target = try ProviderVault.shared().target(for: change)
            let action = target == nil ? String(localized: "Save new login") : String(localized: "Update password")
            var detail = [site.address, change.user]
            if let target, target.issuer != site.address { detail.append(target.issuer) }
            if target?.deviceOnly == true { detail.append(String(localized: "On this device only")) }
            return [Choice(title: action, detail: detail.filter { !$0.isEmpty }.joined(separator: " · "),
                           icon: target == nil ? "plus.circle.fill" : "key.fill") { [weak self] in
                guard let self else { throw VaultFailure.cancelled }
                try ProviderVault.shared().save(change, replacing: target)
                self.extensionContext.completeSavePasswordRequest(completionHandler: nil)
            }]
        }
    }
    #endif

    @available(iOS 18, macOS 15, *)
    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        present { [weak self] _ in try self?.logins(serviceIdentifiers, codes: true) ?? [] }
    }

    override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
        fail(.userInteractionRequired)
    }

    override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
        present { [weak self] _ in
            try self?.logins([credentialIdentity.serviceIdentifier], username: credentialIdentity.user) ?? []
        }
    }

    @available(iOS 17, macOS 14, *)
    override func provideCredentialWithoutUserInteraction(for credentialRequest: ASCredentialRequest) {
        fail(.userInteractionRequired)
    }

    @available(iOS 17, macOS 14, *)
    override func prepareInterfaceToProvideCredential(for credentialRequest: ASCredentialRequest) {
        if let identity = credentialRequest.credentialIdentity as? ASPasswordCredentialIdentity {
            prepareInterfaceToProvideCredential(for: identity)
        } else if #available(iOS 18, macOS 15, *),
                  let identity = credentialRequest.credentialIdentity as? ASOneTimeCodeCredentialIdentity {
            prepareOneTimeCodeCredentialList(for: [identity.serviceIdentifier])
        } else if let request = credentialRequest as? ASPasskeyCredentialRequest,
                  let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity,
                  !identity.credentialID.isEmpty {
            present { [weak self] context in
                try self?.assertions(domain: identity.relyingPartyIdentifier, allowed: [identity.credentialID],
                                     hash: request.clientDataHash, context: context) ?? []
            }
        } else {
            fail(.credentialIdentityNotFound)
        }
    }

    @available(iOS 17, macOS 14, *)
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier],
                                        requestParameters: ASPasskeyCredentialRequestParameters) {
        present { [weak self] context in
            guard let self else { return [] }
            let keys = try self.assertions(domain: requestParameters.relyingPartyIdentifier,
                                           allowed: requestParameters.allowedCredentials,
                                           hash: requestParameters.clientDataHash, context: context)
            return try keys + self.logins(serviceIdentifiers)
        }
    }

    @available(iOS 17, macOS 14, *)
    private func assertions(domain: String, allowed: [Data], hash: Data, context: LAContext) throws -> [Choice] {
        try Passkey.all().compactMap { key in
            guard key.domain == domain, allowed.isEmpty || allowed.contains(key.credentialID) else { return nil }
            return Choice(title: key.username, detail: String(localized: "Passkey") + " · " + domain,
                          icon: "person.badge.key.fill") { [weak self] in
                let response = try WebAuthn.assertion(domain: domain, hash: hash, key: key.privateKey(context: context))
                let credential = ASPasskeyAssertionCredential(
                    userHandle: key.userHandle, relyingParty: domain, signature: response.signature,
                    clientDataHash: hash, authenticatorData: response.auth, credentialID: key.credentialID)
                self?.extensionContext.completeAssertionRequest(using: credential, completionHandler: nil)
            }
        }
    }

    @available(iOS 17, macOS 14, *)
    override func prepareInterface(forPasskeyRegistration registrationRequest: ASCredentialRequest) {
        present { [weak self] _ in
            guard let request = registrationRequest as? ASPasskeyCredentialRequest,
                  let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity,
                  request.supportedAlgorithms.contains(.ES256),
                  request.clientDataHash.count == 32, !identity.relyingPartyIdentifier.isEmpty,
                  (1...64).contains(identity.userHandle.count) else { throw VaultFailure.unsupported }
            let domain = identity.relyingPartyIdentifier
            let existing = try Passkey.all().filter { $0.domain == domain }
            if #available(iOS 18, macOS 15, *),
               request.excludedCredentials?.contains(where: { descriptor in
                   existing.contains { $0.credentialID == descriptor.credentialID }
               }) == true {
                self?.fail(.matchedExcludedCredential)
                return []
            }
            if existing.contains(where: { $0.userHandle == identity.userHandle }) { throw VaultFailure.duplicate }
            return [Choice(title: String(localized: "Create a passkey on this device only"),
                           detail: "\(identity.userName) · \(domain)",
                           icon: "person.badge.key.fill") { [weak self] in
                guard let self else { throw VaultFailure.cancelled }
                let key = P256.Signing.PrivateKey()
                let result = WebAuthn.registration(domain: domain, key: key.publicKey)
                let passkey = Passkey(domain: domain, username: identity.userName, userHandle: identity.userHandle,
                                      credentialID: result.id)
                try passkey.store(key)
                let credential = ASPasskeyRegistrationCredential(
                    relyingParty: domain, clientDataHash: request.clientDataHash,
                    credentialID: result.id, attestationObject: result.object)
                ASCredentialIdentityStore.shared.saveCredentialIdentities([passkey.identity]) { _, _ in }
                self.extensionContext.completeRegistrationRequest(using: credential, completionHandler: nil)
            }]
        }
    }
}
