import 'dart:io';

import 'package:authenticator/entities/account_code.dart';
import 'package:authenticator/storage/account_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  late Directory one, two;
  late AccountStore a, b;
  final cloud = <String, ReplicaRecord>{};
  var revision = 0;
  setUp(() async {
    one = await Directory.systemTemp.createTemp('vault-replica-a-');
    two = await Directory.systemTemp.createTemp('vault-replica-b-');
    a = await openTestStore(one);
    b = await openTestStore(two);
    cloud.clear();
  });
  tearDown(() async {
    a.close();
    b.close();
    await one.delete(recursive: true);
    await two.delete(recursive: true);
  });

  // Same change-tag comparison as CKModifyRecordsOperation.
  List<SyncConflict> sync(AccountStore store) {
    final sent = store.pendingRecords;
    for (final record in sent.values) {
      final previous = cloud[record.id];
      if ((previous?.revision ?? '') == record.revision &&
          previous?.body != record.body) {
        cloud[record.id] = ReplicaRecord(
          record.id,
          '${++revision}',
          record.body,
        );
      }
    }
    return store
        .reconcile(sent, cloud.values.toList(), cursor: 'token-$revision')
        .conflicts;
  }

  test('two offline replicas converge without replaying HOTP or matching by display name', () async {
    final account = fixtureAccount('Example')
        .copyWith(password: 'synthetic', recoveryCodes: ['one', 'two']);
    a.insertNewBatch({
      'account': account,
      'counter': fixtureAccount('Counter', counter: 4),
    });
    b.insertNewBatch({'same': account.copyWith(password: 'different')});
    sync(a);
    sync(b);
    sync(a);
    sync(b);
    expect(cloud.length, 2);
    expect(b.accounts.length, 2);
    final key = b.keys.last;
    expect(b.get(key), account);
    final at = DateTime.fromMillisecondsSinceEpoch(59000);
    expect(accountCode(b.get(key)!, at: at), '287082');
    b.replaceIfUnchanged(key, account, account.copyWith(name: 'local edit'));
    b.close();
    b = await openTestStore(two);
    expect(b.pendingRecords.length, 1);
    sync(b);
    sync(a);
    expect(a.get('account')!.name, 'local edit');
    expect(a.get('counter')!.otp!.counter, 4);
    expect(a.pendingRecords, isEmpty);
  });

  test('reverting a queued edit acknowledges the existing tag and HOTP stays local', () {
    final login = fixtureAccount('Example');
    a.insertNewBatch({'item': login});
    sync(a);
    sync(b);
    final before = cloud.values.single.revision;
    final edited = login.copyWith(favorite: true);
    a.replaceIfUnchanged('item', login, edited);
    a.replaceIfUnchanged('item', edited, login);
    expect(a.pendingCount, 1);
    sync(a);
    expect(cloud.values.single.revision, before);
    expect(a.pendingCount, 0);

    final local = fixtureAccount('Example', counter: 4);
    a.replaceIfUnchanged('item', login, local);
    expect(a.pendingRecords.values.single.body, isEmpty);
    sync(a);
    sync(b);
    expect(b.keys, isEmpty);
    a.replaceIfUnchanged('item', local, local.withOtp(local.otp!.next()));
    expect(a.get('item')!.otp!.counter, 5);
    expect(a.pendingCount, 0);
  });

  test('edit versus delete waits for an explicit decision, then survives stale delivery', () async {
    final original = fixtureAccount('Example');
    a.insertNewBatch({'item': original});
    sync(a);
    sync(b);
    final key = b.keys.single;
    b.replaceIfUnchanged(key, original, original.copyWith(name: 'offline'));
    a.delete('item', original);
    sync(a);
    final cursor = b.setting('cursor');
    expect(sync(b).single.remote.account, isNull);
    b.close();
    b = await openTestStore(two);
    expect(b.setting('cursor'), cursor);
    final conflict = sync(b).single;
    expect(b.get(key)!.name, 'offline');
    b.resolve(conflict, keepLocal: false);
    sync(b);
    sync(a);
    expect(a.keys, isEmpty);
    expect(b.keys, isEmpty);
    expect(cloud.values.single.body, isEmpty);
    expect(b.setting('cursor'), 'token-$revision');
  });

  test('changes during upload and concurrent changes remain pending until acknowledged', () {
    final original = fixtureAccount('Example');
    a.insertNewBatch({'item': original});
    final sent = a.pendingRecords;
    final entry = sent.values.single;
    final uploaded = ReplicaRecord(entry.id, 'first', entry.body);
    cloud[entry.id] = uploaded;
    final local = original.copyWith(issuer: 'New');
    a.replaceIfUnchanged('item', original, local);
    final result = a.reconcile(sent, [uploaded]);
    expect(result.conflicts, isEmpty);
    expect(result.updates, isEmpty);
    expect(a.pendingRecords.values.single.revision, 'first');
    sync(b);
    b.replaceIfUnchanged(
      b.keys.single,
      original,
      original.copyWith(name: 'remote'),
    );
    sync(b);
    final conflict = sync(a).single;
    expect(conflict.remote.account!.name, 'remote');
    a.resolve(conflict, keepLocal: true);
    sync(a);
    sync(b);
    expect(b.accounts.values.single, local);
    expect(a.pendingRecords, isEmpty);
  });

  test('unsupported data rolls the entire reply back', () {
    a.insertNewBatch({'id': fixtureAccount('Example')});
    sync(a);
    expect(
      () => b.reconcile({}, [
        ...cloud.values,
        const ReplicaRecord('bad', 'v1', '{"v":2}'),
      ], cursor: 'invalid'),
      throwsFormatException,
    );
    expect(b.accounts, isEmpty);
    expect(b.setting('lastSync'), isNull);
    expect(b.setting('cursor'), isNull);
  });
}
