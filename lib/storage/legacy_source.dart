import 'dart:io';

import 'package:hotp/hotp.dart';
import 'package:sqlite3/sqlite3.dart';

import '../entities/account.dart';
import 'legacy_hive_reader.dart';

/// Read the previous release without initializing a new plaintext database.
/// The "imported" marker means its old two-phase Hive verification was interrupted.
class LegacySource(final Directory directory) {
  File file(String name) => File('${directory.path}/$name');

  Future<Map<String, Account>> read() async {
    final path = file('accounts.sqlite3');
    if (!await path.exists()) {
      if ([
        '-wal',
        '-journal',
        '-shm',
      ].any((s) => File('${path.path}$s').existsSync())) {
        throw StateError('Incomplete SQLite source.');
      }
      return readLegacyAccounts(directory.path);
    }
    final db = sqlite3.open(path.path, mode: .readOnly);
    try {
      db.execute('BEGIN');
      if (db.select('PRAGMA quick_check').single.values.single != 'ok') {
        throw StateError('Damaged SQLite source.');
      }
      final tables = db
          .select("SELECT name FROM sqlite_schema WHERE type='table'")
          .map((r) => r['name'])
          .toSet();
      if (!tables.contains('accounts') ||
          !tables.contains('storage_metadata')) {
        throw StateError('Unrecognized SQLite source.');
      }
      final phase = db
          .select(
            "SELECT value FROM storage_metadata WHERE key = 'hive_import_v1'",
          )
          .firstOrNull?['value'];
      final order = tables.contains('account_order')
          ? 'LEFT JOIN account_order USING(account_key) ORDER BY position IS NULL, position, accounts.rowid'
          : 'ORDER BY accounts.rowid';
      final values = <String, Account>{};
      for (final row in db.select('SELECT accounts.* FROM accounts $order')) {
        values[row['account_key'] as String] = Account(
          issuer: row['issuer'] as String,
          name: row['name'] as String?,
          otp: Otp(
            secret: row['secret'] as String,
            type: AccountType.values[row['account_type'] as int],
            digits: row['digits'] as int,
            period: row['period'] as int,
            algorithm: Algorithm.values.byName(
              row['algorithm'] as String? ?? 'sha1',
            ),
            counter: row['counter'] as int?,
            format: OtpFormat.values.byName(
              row['format'] as String? ?? 'decimal',
            ),
          ),
        );
      }
      if (phase == 'complete') return values;
      if (phase == null && values.isEmpty)
        return await readLegacyAccounts(directory.path);
      if (phase != 'imported') throw StateError('Unknown import state.');
      final hive = await readLegacyAccounts(directory.path);
      if (hive.length != values.length ||
          hive.keys.any((key) => hive[key] != values[key])) {
        throw StateError('Interrupted migration verification failed.');
      }
      return values;
    } finally {
      db.close();
    }
  }

  static const names = [
    'accounts.sqlite3',
    'accounts.sqlite3-wal',
    'accounts.sqlite3-shm',
    'accounts.sqlite3-journal',
    'accounts.hive',
    'accounts.hivec',
    'accounts.lock',
  ];

  List<String> get artifacts =>
      names.where((name) => file(name).existsSync()).toList();

  Future<void> clean(List<String> originals) async {
    for (final name in originals.where(names.contains)) {
      final source = file(name);
      if (await source.exists()) await source.delete();
    }
  }
}
