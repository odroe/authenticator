# How Open Authenticator protects a vault

Keep a working sign-in method outside this app. If you keep a password, its second factor and recovery codes together, someone who can read the unlocked vault can use all three. Enable **Settings → App lock** and keep an independent recovery method for important accounts.

## Where data lives

| Location | Contents | Boundary |
| --- | --- | --- |
| `Vault/vault.db` | Login records, notes, favorites, recovery codes, OTP parameters, order, local preferences and sync state | Encrypted together with SQLCipher. File names, sizes and modification times remain observable. |
| Platform secure storage | Random local database key and lock policy | Kept separately from the database. A missing key or policy on an existing vault blocks opening it. |
| Apple credential provider | Interactive access to matching logins and device passkeys, confirmed password saves on iOS 26.2+ | Available only to provisioned builds. The extension verifies the device owner independently of the app's timeout. |
| Passkey file | One encrypted P-256 private key, site, username, opaque user handle and credential ID | The user chooses the file location and password. Anyone who obtains both can use the passkey. |
| Private CloudKit zone | Optional encrypted account records, tombstones and a key verifier | The sync key travels separately through iCloud Keychain. Record IDs, approximate sizes, counts and change timing can be visible to the service. |

The [store](../lib/storage/account_store.dart) passes a random 32-byte raw key to SQLCipher, checks for actual cipher support before writing, uses memory for SQLite temporary storage and checks the database on open. [SQLCipher's page encryption and authentication](https://www.zetetic.net/sqlcipher/design/) cover the database including its indexes. The local unit of integrity is a database page. A valid older copy of the entire file can still be replayed. There is no external monotonic counter or independent signature per row.

- On iOS, the database key uses the [unlocked, device-only Keychain class](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly). The provisioned Mac app uses the shared data-protection Keychain. A local Mac build uses the login Keychain, whose availability and access prompts depend on the user's keychain settings.
- On Android, `flutter_secure_storage` uses AES-GCM for stored values and [Android Keystore](https://developer.android.com/privacy-and-security/keystore) for key protection. Automatic reset on error is disabled. Hardware protection depends on the device.
- The Apple vault directory is marked as excluded from backup. Android disables app backup and excludes app files, databases and preferences from cloud backup and device transfer. Do not depend on an OS backup, reinstallation or a copied database to recover device-bound secrets.

## Recovering a passkey

Each passkey needs a recovery copy before registration can finish. The local signing key stays in the user-presence-protected Keychain. Choose a recovery method independently of login sync.

**iCloud.** If available at registration, confirm the iCloud action to upload one encrypted credential to the private `PasskeysV1` zone. You can also request this from a file-backed key’s details after verifying your identity. A dedicated key travels via iCloud Keychain. Registration requires a successful CloudKit readback and decryption on the originating device. This cannot verify delivery of the separate key to another device. Enable iCloud Keychain there and test recovery before switching devices. Losing the key makes these copies unreadable.

Choose **Restore passkey → iCloud → View iCloud backups** to review or recover individual items with device authentication. Review the site before signing in. To discard a cloud copy, remove its local key first, then select the copy in that list and confirm removal. Other devices keep their keys. An interrupted registration can leave a backup even if the site did not accept the key. Check the website before cleanup.

**Encrypted file.** Save each `.oapasskey` file somewhere accessible after losing the device. Keep its unique password separately. File recovery restores one passkey. It does not include a login password, codes or other vault contents. Verify sign-in from a second device before relying on the file. A document saved only on a lost device cannot help. The app cannot reset a forgotten file password or detect deletion of a copy held elsewhere.

[OAPK v1](../apple/PasskeyArchive.swift) uses a random 16-byte salt, PBKDF2-HMAC-SHA256 with [600,000 iterations](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html#pbkdf2) and the NFC-normalized UTF-8 password. AES-256-GCM authenticates the header and salt with the ciphertext. The default file name includes a short public credential ID prefix. A copied file permits offline password guesses. Prefer a long, randomly generated password. Keep another sign-in method while registering or restoring a passkey.

## Android network access

The [Android release manifest](../android/app/src/release/AndroidManifest.xml) removes `INTERNET` and unregisters the scanner library’s upload backend. QR scanning uses the [bundled ML Kit model](https://developers.google.com/ml-kit/vision/barcode-scanning/android). The merged package retains `ACCESS_NETWORK_STATE` so [JobScheduler](https://developer.android.com/about/versions/14/behavior-changes-14) can handle work left by earlier versions. Opening a website hands the address to an external app. Debug and profile builds use networking for Flutter tooling and may send [ML Kit usage metrics](https://developers.google.com/ml-kit/terms).

## Access and disclosure

App lock starts off. Turning it on, changing the delay or turning it off requires successful system authentication. Fingerprints and faces do not derive the database key. An enabled lock requires device verification at cold start. Cancellation, a lockout or an unavailable system prompt leaves the vault locked. The platform controls device passcode fallback.

Choose immediate relock or 1, 5 or 15 minutes away. On mobile the timer starts on backgrounding. On Mac it also starts when focus leaves the app. The app checks elapsed time on resume. Apple protected-data and Mac sleep/session notifications also request a lock. Losing focus covers the interface, even with app lock off. A cover reduces incidental previews and cannot prevent every screenshot.

Locking closes the database, cancels synchronization and discards unlocked navigation, account data and undo. It also dismisses the native passkey recovery sheet and cancels pending passkey verification in the app. A write already submitted to a server can still complete. Managed runtimes, graphics buffers, keyboards and system services can retain copies. This design assumes a trustworthy operating system and application binary.

Passwords and recovery codes in the detail view are hidden until revealed. They hide again on app switch or after 20 seconds. Editing recovery codes, generating a password and displaying live OTPs deliberately show sensitive text. Treat any QR image in Photos, a clipboard manager or a service's setup page as a separate copy. iOS requests a local clipboard item expiring after 30 seconds. Mac and Android 9+ attempt to clear an unchanged clipboard item after 30 seconds while the app can access it. The app cannot revoke pastes or guarantee clearing after exit.

## Upgrading and recovering

1. Preserve the original app, its data and device credentials. Install an update with the same application identity. Unlock the device first.
2. The [legacy reader](../lib/storage/legacy_source.dart) checks the old SQLite migration state or reads Hive in memory. A completed SQLite import takes precedence over stale Hive files. An interrupted import must match its source. Unexpected states, incomplete sources and unreadable data stop the upgrade.
3. The [migration](../lib/storage/vault_files.dart) writes an encrypted staging database, closes and reopens it, checks identity, full values and order, and compares codes at a fixed instant for usable generators. Malformed legacy credentials are retained for individual repair when they can be read intact.
4. A rename commits the verified database. Only then does the app remove the recorded legacy database, its known sidecars, old Hive files and recognized migration copies. A cleanup error keeps the vault available, shows a warning and retries on the next open. Old device backups and remnants on flash can survive file deletion.

If opening fails, keep the files intact. Retry after unlocking the device, restoring access to its original keychain and making free space. If the vault moved into an Apple App Group, use a build with the original group and signing identity. Do not uninstall, clear storage, downgrade or replace the key. A lost database key cannot be recreated from biometrics. If recovery fails, use the service's account recovery process. There is no portable whole-vault export or restore workflow.

Deleting an account commits immediately. Only the most recent deletion can be undone, for 12 seconds in the unlocked session. Locking, exit or another deletion ends the opportunity. Undo restores the original ID, ordinal position where possible, OTP counter and other fields. It cannot overwrite a reused ID. Deleting a login keeps its device passkeys. Deleting a passkey removes the private key on that device. The website registration, other devices and independent recovery files remain. Revoke the registration at the website if you lose a copy.

## Sync, conflicts and loss

Sync is opt-in on each supported Apple device. It copies passwords, usernames, websites, notes, favorites, recovery codes, TOTP and Steam Guard settings. This exchange excludes app lock, sort order and passkeys. **An entire login containing HOTP stays local** to avoid two devices advancing the same counter offline. Converting a synced entry to HOTP removes the previous cloud copy. Removing HOTP makes the remaining login eligible again.

The app compares independent random IDs, never display names. Separate additions can have identical labels. A local deletion becomes an encrypted tombstone for a previously shared ID. A missing record does not imply deletion. Offline edits remain queued in the encrypted database.

For simultaneous edits or an edit versus deletion, open **Settings → iCloud sync → Compare versions**. Passwords, notes and recovery codes are masked until individually revealed. Compare changed verification methods using their live codes. Choosing a version replaces all fields of the other version. Confirm any remaining recovery codes with the service.

The original Apple Account and the [synchronizable Keychain item](https://developer.apple.com/documentation/security/ksecattrsynchronizable) are both needed. If either is missing, local use continues and sync stops making progress. Sign back into the original account and check iCloud Keychain on a trusted device. Disabling sync retains both local and cloud copies. It does not revoke a key already obtained by another device.

A device or process with access to the sync key and records can decrypt them. There is no independent recovery secret, device revocation protocol, remote wipe or app-managed key rotation. If a trusted device is lost, secure your Apple Account and rotate affected credentials at their issuers. Sync propagates deletions and cannot serve as an independent recovery copy. We make no end-to-end encryption or external security audit claim.

[Apple integration and signed-device checks](APPLE.md) · [Back to the project](../README.md)
