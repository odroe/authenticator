# Open Authenticator

**An Apple-first personal credential manager for passwords, verification codes, passkeys and recovery codes.** Start with a login or a single code. Add the other sign-in methods to that account whenever you need them.

[简体中文](README.zh-CN.md) · [iPhone](docs/images/iphone.png) · [Android](docs/images/android.png) · [Security and recovery](docs/SECURITY.md) · [Apple integration](docs/APPLE.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/mac-dark.png">
  <img src="docs/images/mac-light.png" alt="Open Authenticator on Mac showing the library, login list and a selected account with a password, verification code, passkey and recovery codes">
</picture>

*Screens from the running app use fictional accounts and public test vectors.*

## Everyday use

- **Find a login.** Search service, username or website, choose a favorite or filter by credential. On Mac, see the selected account alongside the list. The layout adapts to iPad split view, compact phones and larger type.
- **Create a password.** Generate one in the editor. A local review finds reused, short and single-character passwords without sending them to a remote service.
- **Set up verification.** Scan a QR code, choose an image, paste a setup link or enter the key. Review TOTP, HOTP or Steam Guard settings before saving. Google Authenticator transfers and guided Microsoft account setup are supported.
- **Keep recovery codes separate from daily use.** Copying leaves the code intact. Mark it used after the service accepts it.
- **Use a passkey.** In a provisioned Apple build, enable Open Authenticator in AutoFill, then create a passkey from the website or app. Choose an encrypted file or, when offered, an iCloud copy. Save the file somewhere accessible from another device and keep its password separately. You can also save an iCloud copy from the passkey details. On the new device, choose **Passkeys → Restore passkey**. The same website and username link a passkey to a saved login.

## Platform support

| Feature | iPhone / iPad | Mac | Android |
| --- | --- | --- | --- |
| Local encrypted vault, passwords, codes, recovery, optional app lock | iOS 15+ | macOS 12+ | Android 7+ |
| Password AutoFill and opt-in iCloud sync¹ | iOS 15+ | macOS 12+ | — |
| Passkey registration and sign-in¹ | iOS 17+ | macOS 14+ | — |
| Decimal TOTP AutoFill¹ | iOS 18+ | macOS 15+ | — |
| Save and update passwords from AutoFill¹ | iOS 26.2+ | — | — |

¹ Requires the [Connected build and Apple capabilities](docs/APPLE.md). A regular checkout builds the local edition. The provider and iCloud integration still need signed, multi-device acceptance testing.

Local storage uses SQLCipher even with app lock off. Enable **Settings → App lock** to require device authentication. Sync propagates edits and deletions. Keep an independent way to recover each account, especially before replacing a device. Vault sync excludes passkeys, HOTP logins, list order and app lock. [Read about migration, conflicts and key loss](docs/SECURITY.md).

On Mac, use **⌘F** to search, **⌘N** to add, **⌘G** to generate a password, **⌘,** for settings and **⌘L** to lock or set up a lock. In split view, use **↑** and **↓** to move through filtered logins and passkeys.

## Build and test

Use Flutter 3.50+ with Dart 3.14+, Node.js for JavaScript tests, Xcode with the iOS 26.2+ SDK and CocoaPods for Apple builds, and the Android SDK with Java 17 for Android. Keep `odroe.ootp.authenticator` for upgrades.

```sh
flutter pub get
flutter analyze
flutter test
(cd pub/hotp && dart test --platform vm,node)
(cd pub/totp && dart test --platform vm,node)

flutter build macos --release
flutter build ios --simulator --debug
flutter build apk --debug
flutter build apk --release
```

The root workspace resolves [hotp](pub/hotp/) and [totp](pub/totp/) locally. They implement [RFC 4226](https://www.rfc-editor.org/rfc/rfc4226) and [RFC 6238](https://www.rfc-editor.org/rfc/rfc6238). See [Apple verification](docs/APPLE.md) for the native protocol and integration tests. Android release signing is external to this repository. The release manifest removes the `INTERNET` permission. QR scanning uses the bundled model.

Never put real credentials, setup links, QR images or vault files in issues, screenshots or test fixtures.

## License

[MIT](LICENSE) · [Native dependency notices](assets/licenses/)
