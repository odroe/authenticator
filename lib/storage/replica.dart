part of 'account_store.dart';

/// An empty record is a permanent tombstone. A revision is an opaque CloudKit
/// change tag, never a wall clock or a user-editable account label.
class const ReplicaRecord(
  final String id,
  final String revision,
  final String body,
) {
  Map<String, String> toMap() => {'id': id, 'revision': revision, 'body': body};

  Account? get account {
    if (body.isEmpty) return null;
    final data = decodeAccount(body);
    if (data.otp?.type == .HOTP) throw StateError('HOTP is device-local.');
    return data;
  }
}

class SyncConflict(
  final String key,
  final Account? local,
  final ReplicaRecord remote,
) {
  // Validate the preview inside the same transaction as the rest of the batch.
  final Account? incoming = remote.account;
}

typedef ReplicaUpdates = Map<String, Account?>;

extension VaultReplica on AccountStore {
  String _body(Account? account) =>
      account == null || account.otp?.type == .HOTP
      ? ''
      : encodeAccount(account);

  // New, device-only items have no cloud copy to remove. A previously
  // replicated login converted to HOTP still needs to send a tombstone.
  static const _queue = r'''
    FROM changes LEFT JOIN accounts USING (account_key)
    WHERE pending = 1 AND (revision IS NOT NULL OR
      (record IS NOT NULL AND json_extract(record, '$.otp.type') IS NOT 'HOTP'))
  ''';

  int get pendingCount =>
      _database.select('SELECT COUNT(*) $_queue').single.values.single as int;

  Map<String, ReplicaRecord> get pendingRecords {
    final result = <String, ReplicaRecord>{};
    for (final row in _database.select(
      'SELECT remote_id, revision, record $_queue',
    )) {
      final id = row['remote_id'] as String;
      final record = row['record'] as String?;
      final body = record == null ? '' : _body(decodeAccount(record));
      final revision = row['revision'] as String? ?? '';
      result[id] = ReplicaRecord(id, revision, body);
    }
    return result;
  }

  void _ack(String key, ReplicaRecord remote, {bool pending = false}) {
    _database.execute(
      'UPDATE changes SET revision = ?, pending = ? WHERE account_key = ?',
      [remote.revision, pending ? 1 : 0, key],
    );
  }

  Account? _receive(String key, ReplicaRecord remote) {
    final account = remote.account;
    if (account == null) {
      _database.execute('DELETE FROM accounts WHERE account_key = ?', [key]);
    } else {
      _database.execute(
        'INSERT INTO accounts (account_key,record,position) '
        'VALUES (?, ?, (SELECT COALESCE(MAX(position), -1) + 1 FROM accounts)) '
        'ON CONFLICT(account_key) DO UPDATE SET record = excluded.record',
        [key, encodeAccount(account)],
      );
    }
    _ack(key, remote);
    return account;
  }

  /// Compare the *current* content to both the request and the reply. A local
  /// edit made during an upload stays queued with the newly acknowledged base.
  ({List<SyncConflict> conflicts, ReplicaUpdates updates}) reconcile(
    Map<String, ReplicaRecord> sent,
    List<ReplicaRecord> incoming, {
    String? cursor,
  }) => _write(() {
    final conflicts = <SyncConflict>[];
    final updates = <String, Account?>{};
    final seen = <String>{};
    for (final remote in incoming) {
      if (remote.id.isEmpty ||
          remote.revision.isEmpty ||
          !seen.add(remote.id)) {
        throw StateError('Invalid replica response.');
      }
      final row = _database.select(
        'SELECT * FROM changes WHERE remote_id = ?',
        [remote.id],
      ).firstOrNull;
      if (row == null) {
        final key = randomId();
        _database.execute('INSERT INTO changes VALUES (?, ?, ?, 0)', [
          key,
          remote.id,
          remote.revision,
        ]);
        final value = _receive(key, remote);
        if (value != null) updates[key] = value;
        continue;
      }
      final key = row['account_key'] as String;
      final revision = row['revision'] as String?;
      // CloudKit reuses the existing tag when an edit was reverted locally
      // before upload. A matching reply still acknowledges that queued edit.
      if (revision == remote.revision && sent[remote.id]?.body != remote.body)
        continue;
      final current = get(key);
      if (_body(current) == remote.body) {
        _ack(key, remote);
      } else if (sent[remote.id]?.body == remote.body) {
        _ack(key, remote, pending: true);
      } else if (row['pending'] == 1 || current?.otp?.type == .HOTP) {
        conflicts.add(SyncConflict(key, current, remote));
      } else {
        updates[key] = _receive(key, remote);
      }
    }
    // Missing records are never interpreted as deletions. Deletion is explicit.
    if (!seen.containsAll(sent.keys))
      throw StateError('Incomplete cloud acknowledgement.');
    // Conflict previews live only in memory. Replay the uncommitted delta on
    // relaunch until each conflicting version has an explicit disposition.
    if (cursor != null && conflicts.isEmpty) setSetting('cursor', cursor);
    setSetting('lastSync', DateTime.now().toUtc().toIso8601String());
    return (conflicts: conflicts, updates: updates);
  });

  void resolve(SyncConflict conflict, {required bool keepLocal}) => _write(() {
    _expect(conflict.key, conflict.local);
    if (keepLocal) {
      _ack(conflict.key, conflict.remote, pending: true);
    } else {
      _receive(conflict.key, conflict.remote);
    }
  });
}
