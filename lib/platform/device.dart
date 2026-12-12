import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';

import '../storage/legacy_source.dart';
import '../storage/vault_files.dart';

enum LockAfter(final Duration? delay) {
  off(null),
  immediately(Duration.zero),
  minute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15)),
}

class const Passkey(
  final String id,
  final String domain,
  final String username,
) {
  factory fromMap(Map data) => Passkey(
    data['id'] as String,
    data['domain'] as String,
    data['username'] as String,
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
    return Device._(
      VaultFiles(
        directory,
        LegacySource(
          documents,
          temporary: Platform.isIOS || Platform.isAndroid
              ? Directory.systemTemp
              : null,
        ),
      ),
      FlutterSecureStorage(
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
      ),
      group != null,
      settings?['passkeys'] == 'available',
    );
  }

  @override
  Future<LockAfter> readPolicy() async {
    final value = await _keys.read(key: _policy);
    if (value != null) return LockAfter.values.byName(value);
    if (files.exists) throw StateError('Missing unlock policy.');
    await savePolicy(.off);
    return .off;
  }

  @override
  Future<void> savePolicy(LockAfter policy) async {
    await _keys.write(key: _policy, value: policy.name);
    if (await _keys.read(key: _policy) != policy.name) {
      throw StateError('Unable to persist the lock policy.');
    }
  }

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
    final existing = await _keys.read(key: _key);
    if (existing != null) return existing;
    if (files.exists) throw StateError('Vault key unavailable.');
    final source = Random.secure();
    final key = List.generate(
      32,
      (_) => source.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _keys.write(key: _key, value: key);
    if (await _keys.read(key: _key) != key)
      throw StateError('Key verification failed.');
    return key;
  }

  @override
  Future<List<Passkey>> passkeys() async {
    if (!appleServices) return const [];
    final data = await vaultPlatform.invokeListMethod<Map>('passkeys');
    return data!.map(Passkey.fromMap).toList();
  }

  @override
  Future<void> deletePasskey(String id) =>
      vaultPlatform.invokeMethod<void>('deletePasskey', id);
}
