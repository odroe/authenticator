import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../entities/account.dart';
import 'account_codec.dart';

part 'replica.dart';

String randomId([int bytes = 16]) {
  final source = Random.secure();
  return base64Url
      .encode(List.generate(bytes, (_) => source.nextInt(256)))
      .replaceAll('=', '');
}

/// A single open connection belongs to one unlocked session. All writes compare
/// the snapshot shown to the user inside the same transaction as the mutation.
class AccountStore._(final Database _database) {
  static AccountStore open(String path, String key, {bool create = false}) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
      throw StateError('Invalid vault key.');
    }
    final db = sqlite3.open(path, mode: create ? .readWriteCreate : .readWrite);
    try {
      // Stock SQLite silently ignores unknown pragmas. Refuse to write unless
      // the linked library actually supports SQLCipher.
      if (db.select('PRAGMA cipher_version').isEmpty) {
        throw UnsupportedError('SQLCipher is unavailable.');
      }
      db.execute('''PRAGMA key = "x'$key'"''');
      db.execute('PRAGMA busy_timeout = 3000');
      db.execute('PRAGMA temp_store = MEMORY');
      db.execute('PRAGMA synchronous = FULL');
      if (create) {
        db.execute('''CREATE TABLE accounts (
          account_key TEXT PRIMARY KEY NOT NULL,
          record TEXT NOT NULL,
          position INTEGER NOT NULL
        )''');
        db.execute('CREATE INDEX display_order ON accounts (position)');
        db.execute(
          'CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
        );
        db.execute('''CREATE TABLE changes (
          account_key TEXT PRIMARY KEY NOT NULL,
          remote_id TEXT NOT NULL UNIQUE,
          revision TEXT, pending INTEGER NOT NULL
        )''');
        db.userVersion = 1;
      }
      if (db.userVersion != 1 ||
          db.select('PRAGMA quick_check').single.values.single != 'ok') {
        throw StateError('Unsupported or damaged vault.');
      }
      return AccountStore._(db);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  // SQLite changes this value on this connection only when a different
  // connection commits, e.g. the iOS password provider while the app is away.
  int get dataVersion =>
      _database.select('PRAGMA data_version').single.values.single as int;

  Map<String, Account> get accounts => {
    for (final row in _database.select(
      'SELECT account_key, record FROM accounts ORDER BY position, rowid',
    ))
      row['account_key'] as String: decodeAccount(row['record'] as String),
  };

  Account? get(String key) {
    final rows = _database.select(
      'SELECT record FROM accounts WHERE account_key = ?',
      [key],
    );
    return rows.isEmpty ? null : decodeAccount(rows.single['record'] as String);
  }

  String? setting(String key) =>
      _database.select('SELECT value FROM settings WHERE key = ?', [
            key,
          ]).firstOrNull?['value']
          as String?;

  void setSetting(String key, String value) => _database.execute(
    'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
    [key, value],
  );

  void finishMigration() => _write(() {
    setSetting('cleanup', '[]');
    setSetting('migrated', 'true');
  });

  T _write<T>(T Function() operation) {
    _database.execute('BEGIN IMMEDIATE');
    try {
      final result = operation();
      _database.execute('COMMIT');
      return result;
    } catch (_) {
      if (!_database.autocommit) _database.execute('ROLLBACK');
      rethrow;
    }
  }

  void _expect(String key, Account? expected) {
    if (get(key) != expected)
      throw StateError('Account changed. Reopen it and try again.');
  }

  void _markChanged(String key) {
    _database.execute(
      'INSERT INTO changes (account_key, remote_id, pending) VALUES (?, ?, 1) '
      'ON CONFLICT(account_key) DO UPDATE SET pending = 1',
      [key, randomId()],
    );
  }

  void _insert(String key, Account account) {
    _database.execute(
      'INSERT INTO accounts (account_key, record, position) '
      'VALUES (?, ?, (SELECT COALESCE(MAX(position), -1) + 1 FROM accounts))',
      [key, encodeAccount(account)],
    );
    _markChanged(key);
  }

  /// Historical labels can be duplicates. Interactive batch imports require a
  /// unique pair of service and username, including within the incoming batch.
  void insertNewBatch(Map<String, Account> records, {bool migration = false}) {
    _write(() {
      final labels = migration
          ? null
          : accounts.values.map((a) => a.labels).toSet();
      for (final entry in records.entries) {
        if (labels?.add(entry.value.labels) == false) {
          throw StateError('An account already exists.');
        }
        _insert(entry.key, entry.value);
      }
    });
  }

  void replaceIfUnchanged(String key, Account expected, Account value) =>
      _write(() {
        _expect(key, expected);
        if (value == expected) return;
        _database.execute(
          'UPDATE accounts SET record = ? WHERE account_key = ?',
          [encodeAccount(value), key],
        );
        if (expected.otp?.type != .HOTP || value.otp?.type != .HOTP) {
          _markChanged(key);
        }
      });

  List<String> get keys => [
    for (final row in _database.select(
      'SELECT account_key FROM accounts ORDER BY position, rowid',
    ))
      row['account_key'] as String,
  ];

  void _applyOrder(List<String> order) {
    final update = _database.prepare(
      'UPDATE accounts SET position = ? WHERE account_key = ?',
    );
    try {
      for (final (position, key) in order.indexed) {
        update.execute([position, key]);
      }
    } finally {
      update.close();
    }
  }

  void reorder(List<String> order) => _write(() {
    final current = keys;
    if (order.length != current.length || !order.toSet().containsAll(current)) {
      throw StateError('Account list changed.');
    }
    _applyOrder(order);
  });

  int delete(String key, Account expected) => _write(() {
    _expect(key, expected);
    final index = keys.indexOf(key);
    _database.execute('DELETE FROM accounts WHERE account_key = ?', [key]);
    _markChanged(key);
    return index;
  });

  void restore(String key, Account account, int index) => _write(() {
    _expect(key, null);
    final order = keys;
    _insert(key, account);
    order.insert(min(index, order.length), key);
    _applyOrder(order);
  });

  void close() => _database.close();
}
