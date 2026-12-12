import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import '../entities/account.dart';
import '../entities/account_code.dart';
import 'account_store.dart';
import 'legacy_source.dart';

/// The final file name is the commit point. No plaintext file is modified
/// before the encrypted database has been closed, reopened and compared.
class VaultFiles(
  final Directory directory,
  final LegacySource legacy, {
  final Directory? privateDirectory,
}) {
  File get database => File('${directory.path}/vault.db');
  bool get exists => database.existsSync();
  File get _marker =>
      File('${(privateDirectory ?? directory).path}/uses-app-group');
  File get _previous => File('${privateDirectory!.path}/vault.db');
  bool get adopting => privateDirectory != null && _previous.existsSync();

  /// A local build cannot see the shared container. Remember a successful
  /// switch in the private sandbox so downgrading cannot open an empty vault.
  void checkLocation() {
    if (adopting && exists) throw const VaultLocationError();
    if (_marker.existsSync() &&
        (privateDirectory == null || !exists && !adopting)) {
      throw const VaultLocationError();
    }
  }

  Future<AccountStore> open(String key) async {
    checkLocation();
    if (adopting) {
      // Recover the rollback journal and verify the old encrypted file before
      // the atomic move. Keep all identifiers, sync state and ordering intact.
      final previous = AccountStore.open(_previous.path, key);
      try {
        previous.accounts;
      } finally {
        previous.close();
      }
      await directory.create(recursive: true);
      await _marker.create();
      await _previous.rename(database.path);
    }
    if (!exists) {
      await directory.create(recursive: true);
      final originals = legacy.artifacts;
      final snapshot = await legacy.read();
      final staging = File('${database.path}.import');
      for (final suffix in ['', '-journal', '-wal', '-shm']) {
        final file = File('${staging.path}$suffix');
        if (await file.exists()) await file.delete();
      }
      final destination = AccountStore.open(staging.path, key, create: true);
      try {
        destination.insertNewBatch(snapshot, migration: true);
        destination.setSetting('cleanup', jsonEncode(originals));
      } finally {
        destination.close();
      }
      final check = AccountStore.open(staging.path, key);
      try {
        _verify(snapshot, check.accounts);
      } finally {
        check.close();
      }
      await staging.rename(database.path);
    }
    final store = AccountStore.open(database.path, key);
    try {
      if (privateDirectory != null && !_marker.existsSync())
        await _marker.create();
      final cleanup = store.setting('cleanup');
      if (cleanup != null && cleanup != '[]') {
        try {
          await legacy.clean((jsonDecode(cleanup) as List).cast<String>());
          store.setSetting('cleanup', '[]');
          store.setSetting('migrated', 'true');
        } on FileSystemException {
          // Keep accounts available. The UI reports incomplete cleanup and
          // the next unlock retries only the recorded legacy file names.
        }
      }
      return store;
    } catch (_) {
      store.close();
      rethrow;
    }
  }

  static void _verify(
    Map<String, Account> original,
    Map<String, Account> restored,
  ) {
    if (!mapEquals(original, restored) ||
        !listEquals(original.keys.toList(), restored.keys.toList())) {
      throw StateError('Vault migration verification failed.');
    }
    final instant = DateTime.fromMillisecondsSinceEpoch(
      1234567890000,
      isUtc: true,
    );
    for (final entry in original.entries) {
      String code;
      try {
        code = accountCode(entry.value, at: instant);
      } on FormatException {
        // Exact equality above preserves malformed legacy values for repair.
        continue;
      }
      if (accountCode(restored[entry.key]!, at: instant) != code) {
        throw StateError('Verification code changed during migration.');
      }
    }
  }
}

class const VaultLocationError() implements Exception;
