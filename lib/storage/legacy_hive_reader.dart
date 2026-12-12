import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:hive/hive.dart';

import '../entities/account.dart';
import 'legacy_adapters.dart';

/// Use Hive's in-memory backend, including its frame checksum validation.
/// Follow Hive's compaction priority without letting it rename or repair files.
Future<Map<String, Account>> readLegacyAccounts(String directory) async {
  final primary = File('$directory/accounts.hive');
  final source = await primary.exists()
      ? primary
      : File('$directory/accounts.hivec');
  if (!await source.exists()) {
    if (await File('$directory/accounts.lock').exists()) {
      throw StateError('Legacy storage is incomplete.');
    }
    return {};
  }
  final bytes = await source.readAsBytes();
  final accounts = await Isolate.run(() => _decode(bytes));
  if (!listEquals(bytes, await source.readAsBytes())) {
    throw StateError('Legacy storage changed while being read.');
  }
  return accounts;
}

Future<Map<String, Account>> _decode(Uint8List bytes) async {
  Hive.registerAdapter(AccountTypeAdapter());
  Hive.registerAdapter(AccountAdapter());
  try {
    final box = await Hive.openBox<Account>(
      'accounts',
      bytes: bytes,
      crashRecovery: false,
    );
    final result = <String, Account>{};
    for (final key in box.keys) {
      if (key is! String) throw StateError('Unexpected legacy key type.');
      final value = box.get(key);
      if (value == null) throw StateError('Unreadable legacy record.');
      result[key] = value;
    }
    return result;
  } finally {
    await Hive.close();
  }
}
