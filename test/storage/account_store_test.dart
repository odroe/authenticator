import 'dart:convert';
import 'dart:io';

import 'package:authenticator/entities/account.dart';
import 'package:authenticator/entities/account_code.dart';
import 'package:authenticator/repository.dart';
import 'package:authenticator/storage/account_store.dart';
import 'package:authenticator/storage/legacy_adapters.dart';
import 'package:authenticator/storage/legacy_source.dart';
import 'package:authenticator/storage/vault_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support.dart';

class _DeferredCleanup(super.directory) extends LegacySource {
  @override
  Future<void> clean(List<String> originals) async =>
      throw const FileSystemException('Test cleanup failure');
}

void main() {
  late Directory dir;
  final open = <AccountStore>[];
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('auth-vault-test-');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0))
      Hive.registerAdapter(AccountTypeAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(AccountAdapter());
  });
  tearDown(() async {
    for (final store in open) {
      store.close();
    }
    open.clear();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<AccountStore> unlock() async {
    final store = await openTestStore(dir);
    open.add(store);
    return store;
  }

  Future<void> seedHive(Map<dynamic, Account> entries) async {
    final box = await Hive.openBox<Account>('accounts');
    await box.putAll(entries);
    await Hive.close();
  }

  File source(String name) => File('${dir.path}/accounts.$name');

  void seedSqlite({String? phase = 'complete', bool extended = false}) {
    final db = sqlite3.open(source('sqlite3').path);
    db.execute('''CREATE TABLE accounts (
      account_key TEXT PRIMARY KEY NOT NULL, account_type INTEGER NOT NULL,
      issuer TEXT NOT NULL, name TEXT, secret TEXT NOT NULL,
      digits INTEGER NOT NULL, period INTEGER NOT NULL)''');
    db.execute(
      'CREATE TABLE storage_metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    if (phase != null)
      db.execute("INSERT INTO storage_metadata VALUES ('hive_import_v1', ?)", [
        phase,
      ]);
    for (final key in ['z', 'a']) {
      db.execute('INSERT INTO accounts VALUES (?, 1, ?, NULL, ?, 6, 30)', [
        key,
        key,
        publicSeed,
      ]);
    }
    if (extended) {
      db.execute(
        "ALTER TABLE accounts ADD COLUMN algorithm TEXT NOT NULL DEFAULT 'sha256'",
      );
      db.execute('ALTER TABLE accounts ADD COLUMN counter INTEGER');
      db.execute(
        "ALTER TABLE accounts ADD COLUMN format TEXT NOT NULL DEFAULT 'decimal'",
      );
      db.execute(
        "UPDATE accounts SET account_type=0, counter=42 WHERE account_key='a'",
      );
    }
    db.close();
  }

  test('encrypted logins survive restart, reject another key and hide all fields on disk', () async {
    final store = await unlock();
    final login =
        fixtureAccount(
          'Private fixture',
          name: 'example@test.invalid',
          counter: 7,
        ).copyWith(
          password: 'synthetic-password-secret',
          recoveryCodes: ['recovery-123'],
          notes: 'private-notes',
        );
    store.insertNewBatch({'stable': login});
    store.close();
    open.remove(store);
    final files = filesFor(dir);
    await expectLater(files.open('0' * 64), throwsA(isA<SqliteException>()));
    await expectLater(files.open(''), throwsStateError);
    final reopened = await unlock();
    expect(reopened.get('stable'), login);
    for (final file in dir.listSync(recursive: true).whereType<File>()) {
      final bytes = latin1.decode(await file.readAsBytes());
      for (final value in [
        publicSeed,
        login.issuer,
        login.password,
        login.notes,
        login.recoveryCodes.single,
      ]) {
        expect(
          bytes.contains(value),
          isFalse,
          reason: 'Plaintext in ${file.uri.pathSegments.last}',
        );
      }
    }
  });

  test('real Hive 2.0.4 import verifies nullable names and compaction files before cleanup', () async {
    // Generated with the historical adapters on Dart 2.19.6, public RFC seed.
    final original = base64Decode(
      'egAAAAETUkZDIEZpeHR1cmUgMDp1c2VyMCEGACABAQQNAAAAUkZDIEZpeHR1cmUgMAIEBQAAAHVzZXIwAwQgAAAAR0VaREdOQlZHWTNUUU9KUUdFWkRHTkJWR1kzVFFPSlEEAQAAAAAAABhABQEAAAAAAAA+QMkxd3NwAAAAARJSRkMgRml4dHVyZSAxOm51bGwhBgAgAQEEDQAAAFJGQyBGaXh0dXJlIDECAAMEIAAAAEdFWkRHTkJWR1kzVFFPSlFHRVpER05CVkdZM1RRT0pRBAEAAAAAAAAYQAUBAAAAAAAAPkCPjue/egAAAAETUkZDIEZpeHR1cmUgMjp1c2VyMiEGACABAQQNAAAAUkZDIEZpeHR1cmUgMgIEBQAAAHVzZXIyAwQgAAAAR0VaREdOQlZHWTNUUU9KUUdFWkRHTkJWR1kzVFFPSlEEAQAAAAAAABhABQEAAAAAAAA+QHMKaDA=',
    );
    await source('hivec').writeAsBytes(original, flush: true);
    await File('${dir.path}/unrelated.hive').writeAsString('other');
    final store = await unlock();
    for (var i = 0; i < 3; i++) {
      final name = i == 1 ? null : 'user$i';
      final account = store.get('RFC Fixture $i:$name')!;
      expect(account, fixtureAccount('RFC Fixture $i', name: name));
      expect(
        accountCode(account, at: DateTime.fromMillisecondsSinceEpoch(59000)),
        '287082',
      );
    }
    expect(source('hivec').existsSync(), isFalse);
    expect(File('${dir.path}/unrelated.hive').existsSync(), isTrue);
    expect(store.setting('migrated'), 'true');
  });

  test('corruption, incomplete sources and disk failure preserve original Hive for retry', () async {
    await seedHive({'old': fixtureAccount('Acme')});
    final original = await source('hive').readAsBytes();
    await source('hive').writeAsBytes([...original, 1, 2, 3]);
    await expectLater(unlock(), throwsA(anything));
    expect(filesFor(dir).exists, isFalse);
    expect(await source('hive').readAsBytes(), [...original, 1, 2, 3]);
    await source('hive').writeAsBytes(original);
    final staging = Directory('${filesFor(dir).database.path}.import');
    await staging.create();
    await expectLater(unlock(), throwsA(anything));
    expect(await source('hive').readAsBytes(), original);
    await staging.delete();
    expect((await unlock()).get('old')!.issuer, 'Acme');
    expect(await source('hive').exists(), isFalse);
  });

  test('non-string legacy identities are never silently rewritten', () async {
    await seedHive({42: fixtureAccount('Acme')});
    await expectLater(unlock(), throwsStateError);
    expect(source('hive').existsSync(), isTrue);
  });

  test(
    'failed cleanup is visible and retry keeps edits to the encrypted vault',
    () async {
      seedSqlite(extended: true);
      final interrupted = VaultFiles(
        filesFor(dir).directory,
        _DeferredCleanup(dir),
      );
      final first = AccountRepository(await interrupted.open(testKey));
      expect(first.needsCleanup, isTrue);
      expect(first.migrated, isFalse);
      expect(source('sqlite3').existsSync(), isTrue);
      first.advanceHotp('a', first.get('a')!);
      first.dispose();

      final second = AccountRepository(await openTestStore(dir));
      addTearDown(second.dispose);
      expect(second.needsCleanup, isFalse);
      expect(second.migrated, isTrue);
      expect(second.get('a')!.otp!.counter, 43);
      expect(source('sqlite3').existsSync(), isFalse);
    },
  );

  test('switching to an Apple App Group keeps the encrypted history and refuses an empty downgrade', () async {
    final local = filesFor(dir);
    final previous = await local.open(testKey);
    final account = fixtureAccount('Example').copyWith(password: 'example');
    previous.insertNewBatch({'a': account});
    final remote = previous.pendingRecords.keys.single;
    previous.close();
    final shared = VaultFiles(
      Directory('${dir.path}/group'),
      local.legacy,
      privateDirectory: local.directory,
    );
    await expectLater(shared.open('f' * 64), throwsA(anything));
    expect(local.exists, isTrue);
    expect(shared.exists, isFalse);
    final moved = await shared.open(testKey);
    expect(moved.get('a'), account);
    expect(moved.pendingRecords.keys.single, remote);
    moved.close();
    expect(local.exists, isFalse);
    await expectLater(local.open(testKey), throwsA(isA<VaultLocationError>()));
    await shared.database.copy(local.database.path);
    await expectLater(shared.open(testKey), throwsA(isA<VaultLocationError>()));
    expect(local.exists && shared.exists, isTrue);
  });

  test('an orphaned migration copy blocks creation, then only known files are cleaned after verification', () async {
    final temp = await Directory('${dir.path}/temporary').create();
    final copy = await Directory('${temp.path}/auth-hive-read-aBcDeF').create();
    final retained = await File('${copy.path}/other')
        .writeAsString('unrelated');
    final pending = await File('${copy.path}/accounts.hive')
        .writeAsString('staging');
    final files = VaultFiles(
      filesFor(dir).directory,
      LegacySource(dir, temporary: temp),
    );
    await expectLater(files.open(testKey), throwsStateError);
    expect(files.exists, isFalse);
    expect(await pending.exists(), isTrue);
    await seedHive({'a': fixtureAccount('Example')});
    final store = await files.open(testKey);
    open.add(store);
    expect(store.get('a'), fixtureAccount('Example'));
    expect(await pending.exists(), isFalse);
    expect(await retained.readAsString(), 'unrelated');
  });

  test('malformed credentials survive migration for per-item repair', () async {
    final item = fixtureAccount('Damaged', period: 0, digits: -2, secret: '');
    await seedHive({'key': item});
    expect((await unlock()).get('key'), item);
  });

  for (final extended in [false, true]) {
    test(
      'SQLite migration preserves order, legacy defaults and counter, extended=$extended',
      () async {
        seedSqlite(extended: extended);
        await seedHive({'stale': fixtureAccount('Deleted')});
        final store = await unlock();
        expect(store.keys, ['z', 'a']);
        expect(store.get('a')!.otp!.counter, extended ? 42 : null);
        expect(
          store.get('a')!.otp!.algorithm.name,
          extended ? 'sha256' : 'sha1',
        );
        expect(filesFor(dir).legacy.artifacts, isEmpty);
        store.delete('z', store.get('z')!);
        expect((await unlock()).keys, ['a']);
      },
    );
  }

  test('interrupted import compares both sources before switching and never resurrects stale data', () async {
    seedSqlite(phase: 'imported');
    await seedHive({'z': fixtureAccount('Wrong')});
    await expectLater(unlock(), throwsStateError);
    expect(filesFor(dir).exists, isFalse);
    expect(source('sqlite3').existsSync(), isTrue);
    await seedHive({'z': fixtureAccount('z'), 'a': fixtureAccount('a')});
    expect((await unlock()).keys, ['z', 'a']);
  });

  test('unmarked SQLite records block a destructive migration', () async {
    seedSqlite(phase: null);
    await expectLater(unlock(), throwsStateError);
    expect(source('sqlite3').existsSync(), isTrue);
  });

  test('atomic changes reject stale counters, order and partial import after restart', () async {
    final store = await unlock();
    final original = fixtureAccount('Acme', counter: 7);
    final other = fixtureAccount('Other');
    store.insertNewBatch({'k': original, 'o': other});
    final advanced = original.withOtp(original.otp!.next());
    store.replaceIfUnchanged('k', original, advanced);
    expect(
      () => store.replaceIfUnchanged('k', original, other),
      throwsStateError,
    );
    expect(() => store.delete('k', original), throwsStateError);
    expect(() => store.reorder(['k', 'k']), throwsStateError);
    expect(
      () => store.insertNewBatch({'x': fixtureAccount('New'), 'y': original}),
      throwsStateError,
    );
    store.replaceIfUnchanged('k', advanced, advanced.copyWith(issuer: '新服务'));
    store.reorder(['o', 'k']);
    final restored = await unlock();
    expect(restored.keys, ['o', 'k']);
    expect(restored.get('k')!.otp!.counter, 8);
    expect(restored.get('k')!.issuer, '新服务');
    expect(restored.get('x'), isNull);
  });

  test(
    'write failures never publish a new order, code, or pending deletion',
    () async {
      final store = await unlock();
      final account = fixtureAccount('Acme', counter: 1);
      store.insertNewBatch({'k': account, 'o': fixtureAccount('Other')});
      final repo = AccountRepository(store);
      final other = rawDatabase(dir);
      for (final verb in ['UPDATE', 'DELETE']) {
        other.execute(
          "CREATE TRIGGER reject_$verb BEFORE $verb ON accounts "
          "WHEN OLD.account_key='k' BEGIN SELECT RAISE(ABORT, 'test failure'); END",
        );
      }
      other.close();
      final fails = throwsA(isA<SqliteException>());
      expect(() => repo.advanceHotp('k', account), fails);
      expect(() => repo.reorder(['o', 'k']), fails);
      expect(() => repo.delete('k', account), fails);
      expect(repo.undoLabel, isNull);
      expect(repo.items.keys, ['k', 'o']);
      expect(store.keys, ['k', 'o']);
      expect(store.get('k')!.otp!.counter, 1);
    },
  );
}
