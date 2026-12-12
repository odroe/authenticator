import 'dart:async';

import 'package:authenticator/platform/device.dart';
import 'package:authenticator/storage/vault_files.dart';
import 'package:flutter/services.dart';

import 'support.dart' show testKey;

/// Keeps UI fixtures independent of the host Keychain and iCloud account.
class FixtureDevice(final VaultFiles files) implements DeviceAccess {
  LockAfter policy = LockAfter.minute;
  bool keychainAvailable = true;
  bool verified = false;
  int reads = 0;
  int prompts = 0;
  bool passkeySessionClosed = false;
  Completer<bool>? prompt;
  List<Passkey> keys = [];
  Completer<List<Passkey>>? pendingKeys;
  @override
  bool get appleServices => false;
  @override
  bool get supportsPasskeys => keys.isNotEmpty;
  @override
  Future<String> databaseKey() async {
    reads++;
    return testKey;
  }

  @override
  Future<LockAfter> readPolicy() async {
    if (!keychainAvailable) {
      throw PlatformException(
        code: 'Unexpected security result code',
        details: -25308,
      );
    }
    return policy;
  }

  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    if (prompt != null) return prompt!.future;
    return verified;
  }

  @override
  Future<void> savePolicy(LockAfter value) async => policy = value;
  @override
  Future<List<Passkey>> passkeys() => pendingKeys?.future ?? Future.value(keys);
  @override
  Future<void> deletePasskey(String id) async {
    keys = keys.where((item) => item.id != id).toList();
  }

  @override
  Future<void> closePasskeySession() async => passkeySessionClosed = true;
}
