import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';

import '../entities/account.dart';
import '../storage/legacy_source.dart';
import '../storage/vault_files.dart';

enum LockAfter(final Duration? delay) {
  off(null),
  immediately(Duration.zero),
  minute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15)),
}

enum PasskeyBackup() {
  legacy,
  file,
  iCloud,
}

class const Passkey(
  final String id,
  final String domain,
  final String username, {
  final PasskeyBackup backup = .legacy,
}) {
  LoginIdentity? get identity => backup == .legacy
      ? null
      : (domain: domain.toLowerCase(), username: username);

  factory fromMap(Map data) => Passkey(
    data['id'] as String,
    data['domain'] as String,
    data['username'] as String,
    backup: PasskeyBackup.values.byName(data['backup'] as String),
  );
}

abstract interface class DeviceAccess() {
  VaultFiles get files;
  bool get appleServices;
  bool get supportsPasskeys;
  Future<LockAfter> readPolicy();
  Future<void> savePolicy(LockAfter policy);
  Future<bool> authenticate(String reason);
  Future<String> databaseKey();
  Future<List<Passkey>> passkeys();
  Future<void> deletePasskey(String id);
  Future<void> closePasskeySession();
}

const vaultPlatform = MethodChannel('odroe.ootp.authenticator/vault');

class Device._(
  final VaultFiles files,
  final FlutterSecureStorage _keys,
  final bool appleServices,
  final bool supportsPasskeys,
) implements DeviceAccess {
  static const _service = 'odroe.ootp.authenticator.vault';
  static const _key = 'databaseKey';
  static const _policy = 'lockAfter';
  final _auth = LocalAuthentication();

  static Future<Device> prepare() async {
    final documents = await getApplicationDocumentsDirectory();
    final settings = Platform.isIOS || Platform.isMacOS
        ? await vaultPlatform.invokeMapMethod<String, dynamic>('configuration')
        : null;
    final group = settings?['group'] as String?;
    final directory = settings == null
        ? Directory('${(await getApplicationSupportDirectory()).path}/Vault')
        : Directory(settings['path'] as String);
    final privatePath = settings?['privatePath'] as String?;
    return Device._(
      VaultFiles(
        directory,
        LegacySource(
          documents,
          temporary: Platform.isIOS || Platform.isAndroid
              ? Directory.systemTemp
              : null,
        ),
        privateDirectory: privatePath == null ? null : Directory(privatePath),
      ),
      _storage(group),
      group != null,
      settings?['passkeys'] == 'available',
    );
  }

  static FlutterSecureStorage _storage(String? group) => FlutterSecureStorage(
    aOptions: const AndroidOptions(
      resetOnError: false,
      storageNamespace: 'vault',
    ),
    iOptions: IOSOptions(
      accountName: _service,
      groupId: group,
      accessibility: .unlocked_this_device,
    ),
    mOptions: MacOsOptions(
      accountName: _service,
      groupId: group,
      accessibility: .unlocked_this_device,
      usesDataProtectionKeychain: group != null,
    ),
  );

  // macOS ad-hoc builds use the login keychain. A provisioned build needs
  // the shared data-protection keychain. Never overwrite a different key.
  Future<String?> _read(String name) async {
    final current = await _keys.read(key: name);
    if (!files.adopting) return current;
    final original = await _storage(null).read(key: name);
    if (original == null || current != null && original != current) {
      throw const VaultLocationError();
    }
    if (current == null) await _save(name, original);
    return original;
  }

  Future<void> _save(String name, String value) async {
    await _keys.write(key: name, value: value);
    if (await _keys.read(key: name) != value)
      throw StateError('Keychain verification failed.');
  }

  @override
  Future<LockAfter> readPolicy() async {
    files.checkLocation();
    final value = await _read(_policy);
    if (value != null) return LockAfter.values.byName(value);
    if (files.exists) throw StateError('Missing unlock policy.');
    await savePolicy(.off);
    return .off;
  }

  @override
  Future<void> savePolicy(LockAfter policy) => _save(_policy, policy.name);

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason);
    } on LocalAuthException catch (error) {
      if (error.code == .userCanceled || error.code == .systemCanceled)
        return false;
      rethrow;
    }
  }

  @override
  Future<String> databaseKey() async {
    final existing = await _read(_key);
    if (existing != null) return existing;
    if (files.exists) throw StateError('Vault key unavailable.');
    final source = Random.secure();
    final key = List.generate(
      32,
      (_) => source.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _save(_key, key);
    return key;
  }

  @override
  Future<List<Passkey>> passkeys() async {
    if (!appleServices) return const [];
    final data = await vaultPlatform.invokeListMethod<Map>('passkeys');
    return data!.map(Passkey.fromMap).toList()..sort((a, b) {
      if ((a.backup == .legacy) != (b.backup == .legacy)) {
        return a.backup == .legacy ? 1 : -1;
      }
      final site = a.domain.compareTo(b.domain);
      if (site != 0) return site;
      final user = a.username.compareTo(b.username);
      return user == 0 ? a.id.compareTo(b.id) : user;
    });
  }

  @override
  Future<void> deletePasskey(String id) =>
      vaultPlatform.invokeMethod<void>('deletePasskey', id);

  @override
  Future<void> closePasskeySession() =>
      vaultPlatform.invokeMethod<void>('closePasskeySession');
}
