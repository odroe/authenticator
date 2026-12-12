# Apple integration

A fresh checkout works without CloudKit or shared Keychain entitlements. It creates a private, local database. The optional `Connected` configuration selects the signed app and extension entitlements together. **Sync remains off until the user opts in on each device.**

## Provisioning

Use Xcode with the iOS or macOS `Runner.xcworkspace` and the matching CocoaPods installation. Both platforms share [the same Swift code](../apple/) and application identity.

| Target | Identifier | Required capabilities for Connected |
| --- | --- | --- |
| Runner | `odroe.ootp.authenticator` | AutoFill Credential Provider, App Groups, Keychain Sharing and iCloud with CloudKit |
| CredentialProvider | `odroe.ootp.authenticator.CredentialProvider` | AutoFill Credential Provider, App Groups, Keychain Sharing and, for direct iCloud registration, CloudKit |

1. Use the same Apple development team and App Identifier Prefix for both targets. Register [App Group](https://developer.apple.com/documentation/xcode/configuring-app-groups) `group.odroe.ootp.authenticator` and [Keychain access group](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps) `$(AppIdentifierPrefix)odroe.ootp.authenticator` on both. Keep the prefix expansion in Info.plist consistent with the signed entitlements.
2. Associate [CloudKit](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app) container `iCloud.odroe.ootp.authenticator` with Runner and the iOS credential provider. The Mac provider can register using encrypted files alone. To also offer iCloud during Mac registration, add that same container and CloudKit entitlement to the provider and refresh its Mac profile. The provider checks its signed capabilities. Both containing apps can save and restore individual iCloud copies. In the private database the code creates custom zone `CredentialsV1`. `VaultManifest` has `replica` (String) and `proof` (Bytes). `VaultItem` has `sealed` (Bytes). Validate the development schema before deploying it to production. No public database or query indexes are needed.
3. Use profiles containing those capabilities. Set `VAULT_SERVICES = Connected` for the Runner and CredentialProvider targets, or use the [shared build setting](../apple/Connected.xcconfig) from the command line. Do not commit signing material.

### Odroe development builds

Maintainers signed in to Xcode with access to Odroe Inc. can opt this checkout into [the team's development configuration](../apple/Odroe.xcconfig). Create the ignored file `apple/Developer.xcconfig` containing just `#include "Odroe.xcconfig"`. Both workspaces read it for the app and extension, including builds launched from Xcode. An existing local configuration should be reviewed before changing it.

Open **Signing & Capabilities** for both targets in each workspace. Confirm the team and App Group, then confirm the iCloud container on each target that uses CloudKit. Xcode can create a profile with the capabilities enabled but empty group or container lists. Let it finish updating the profile after selecting the identifiers. Use registered devices for these builds.

```sh
flutter pub get
flutter build ipa --release --export-method development
flutter build macos --release
xcrun xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination "generic/platform=macOS" \
  -derivedDataPath "$PWD/build/macos" \
  -archivePath "$PWD/build/macos/archive/Open Authenticator.xcarchive" archive
xcrun xcodebuild -exportArchive \
  -archivePath "$PWD/build/macos/archive/Open Authenticator.xcarchive" \
  -exportPath "$PWD/build/macos/export" -exportOptionsPlist apple/ExportDevelopment.plist
```

These commands create local development builds. The Mac export explicitly selects the Development container. Nothing is published. An Apple Development signature only targets registered devices. For a one-off Connected build with a separately configured team, omit the local override and use the explicit setting below.

```sh
flutter pub get
XCODE_XCCONFIG_FILE="$PWD/apple/Connected.xcconfig" flutter build ios --release
XCODE_XCCONFIG_FILE="$PWD/apple/Connected.xcconfig" flutter build macos --release
```

Adding `--no-codesign` to the iOS build checks compilation and packaging only. Verify both signed bundles with `codesign -d --entitlements :-`. Check the prefix, App Group, provider entitlement, matching versions and the app's iCloud environment before installing. A fork needs its own identifiers throughout and cannot take over an existing install.

On first use of the shared container, the app checks the old key and lock policy, opens the existing database and moves it with its IDs and sync history intact. A marker in the private sandbox blocks a local build from silently starting over. Two existing databases require manual recovery.

## What the extension does

The [credential provider](../apple/Provider/CredentialProviderViewController.swift) requests interaction and verifies the device owner. For filling, it opens the SQLCipher vault read-only and matches the explicitly saved HTTPS host and port against the first, most specific service in the request. It ignores broader domain suggestions, including when the primary service is invalid. Adding a service name alone never grants a site access. Passwords and decimal TOTP codes are offered in the system picker. Counter-based and Steam codes stay in the app. The app does not publish a password or code directory for QuickType.

**Settings → Passkeys & AutoFill** checks the system suggestion store. A disabled store can coexist with a working manual picker. On iOS 18 and macOS 15 or newer, the user can [ask the system to enable the extension](https://developer.apple.com/documentation/authenticationservices/assettingshelper). On iOS 17.4 or macOS 14.4 and newer the app compares stored passkey IDs with recoverable keys on this device. A manual refresh replaces the extension’s suggestions without changing the keys or sending credentials to a website.

On iOS 26.2+, a [save request](https://developer.apple.com/documentation/authenticationservices/assavepasswordrequest) shows the site, username and proposed action. The [provider](../apple/Provider/ProviderVault.swift) only opens an existing database for writing after confirmation. It checks the same site, username and record fingerprint inside the write transaction. An update changes the password only. Ambiguous logins need review in the app. New entries store the HTTPS origin and discard form paths and queries. The main app checks SQLite’s data version on resume and refreshes the list after an external commit. Sync follows the same opt-in and HOTP rules as in-app edits.

Passkey creation starts with the relying party through [AuthenticationServices](https://developer.apple.com/documentation/authenticationservices/ascredentialproviderviewcontroller). Registration accepts ES256, uses a P-256 key pair, and returns a [WebAuthn](https://www.w3.org/TR/webauthn-3/) none-attestation object. The credential ID is a SHA-256 digest of the public point. Assertions bind the relying-party ID and client data hash, require user verification and use a zero signature counter. Apple requires [backup eligibility and backup state](https://developer.apple.com/forums/thread/745605) for these passkeys. Both flags are set for a recoverable credential. Older local-only keys remain visible for cleanup and cannot sign or block registration.

The active private key is stored as a device-only Keychain item with a user-presence access constraint. This is a software key. The system identity store can receive a passkey's username, site, credential ID and user handle. Dart receives only its display metadata and opaque ID. If registration fails at the website after creating a key, check the service before deleting a local registration or retrying.

File-based [registration](../apple/Provider/RegistrationView.swift) waits for the system file exporter to finish and the user to confirm access from another device. The document picker cannot prove that a remote copy exists. Cancellation never finishes registration. Apple permits file access on macOS only through the user-selected read/write entitlement on the Connected provider. [Recovery](../apple/PasskeyRecoveryView.swift) verifies the file and key, shows the site and user, and requires device authentication. Passwords and private keys for this operation remain in Swift.

For [iCloud passkey recovery](../apple/PasskeyCloud.swift), the private `PasskeysV1` zone reuses the manifest and item record types with a separate Keychain service and AES-GCM context. A keyed record ID binds the credential to an immutable record and makes retries idempotent. The app checks the cloud owner and validates the recovered public key after reading back the upload. The Apple Account, iCloud Keychain and an available CloudKit service are required. Selecting the file option never sends the key to CloudKit. Registration and recovery never enable login sync.

## Why CloudKit and a separate key

[CloudVault](../apple/CloudVault.swift) uses private records for versioned changes. A single synced database file would require replacing the complete vault after unrelated edits and distributing its local key. Using only synchronizable Keychain items would give the app little control over conflict review and deletion history. CloudKit plus a separate synchronizable key keeps the local vault independent.

- First enrollment creates a random replica ID and 256-bit key. A create-only manifest with an HMAC-SHA256 proof selects the key. If the manifest is missing, enrollment checks zone metadata and refuses to initialize an occupied zone. Additional devices verify the owner and proof before exchange. A missing key never triggers plaintext upload or automatic key replacement.
- Each CloudKit item holds AES-GCM ciphertext with authenticated context containing the format, account-owner hash, replica ID and random item ID. Even deletion is an encrypted payload. The app checks the original Apple Account before writes and before accepting results. Account-change notifications invalidate pending responses.
- The unlocked app exchanges records on startup, resume, shortly after changes and periodically while running. The [zone change token](https://developer.apple.com/documentation/cloudkit/ckserverchangetoken) is saved with successfully applied changes. Expiration triggers a fresh zone read. A conflicting batch is replayed until resolved, including after a restart.
- Writes compare CloudKit change tags. A retried write with equal content is acknowledged. Concurrent different versions need a decision. An edit during upload keeps its place in the queue. Tombstones persist to protect offline devices. There is no push wake-up, automatic resolution by timestamp or periodic tombstone deletion.

## Reproducible checks

Run from the repository root on a Mac. Use only empty test installations for startup checks.

```sh
flutter build macos --debug
flutter test tool/verify_apple.dart
flutter test -d macos integration_test/startup_test.dart
flutter test -d macos integration_test/desktop_test.dart
flutter test test/storage
```

The protocol check opens a synthetic Dart database using the actual extension SQLCipher framework. It checks a wrong key, site matching, a confirmed insert and update, stale edits, Flutter refresh and the sync queue. It verifies an RFC 6238 vector, passkey file recovery, rejection of damaged or unbacked credentials, the registration public key and relying-party binding of a signature. It also runs the app's CryptoKit code with ephemeral keys, checking manifest proofs, tampering and the binding of records and deletions to their owner, replica and ID. Storage tests use simulated replicas. These checks cannot validate Apple provisioning or the CloudKit service.

### Optional live Development check

Only run [the live check](../tool/verify_cloud.sh) with permission to use the Mac’s signed-in iCloud account and its iCloud Keychain. It requires the Mac export above and checks the signed environment before opening CloudKit.

```sh
bash tool/verify_cloud.sh --test
# To retry cleanup after an interruption, use the UUID printed after Check-
bash tool/verify_cloud.sh --cleanup <UUID>
```

The check uses a fresh private `Check-<UUID>` zone and a test-only Keychain service. Two clients on one Mac exchange synthetic values, inspect the encrypted record, retry a write, conflict and delete. The program checks removal of both test resources, including on an exchange failure. It never opens the local vault, changes the app’s sync preference or enumerates zones. Development record types may outlive a test zone. Keep the test ID until cleanup is confirmed.

**Before a signed release**, use two test devices and disposable credentials. Check first enrollment and missing iCloud Keychain, two-way offline edits, delete versus edit, relaunch during transfer, Apple Account switching, sign-out, timeouts and recovery after connectivity returns. Verify the password and code picker on matching and unrelated sites. Register and use a passkey against a test relying party, cancel authentication, and remove the key. Review Apple privacy disclosures and obtain an independent security review before recommending the build for sole-copy credentials.

The app bundles SQLCipher and implements credential and sync cryptography. Review [Apple's export compliance questions](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for the actual distribution build. The repository leaves the exemption declaration unset.

[Local protection and recovery](SECURITY.md) · [Project home](../README.md)
