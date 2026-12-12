import 'dart:io';

import 'package:authenticator/entities/account.dart';
import 'package:authenticator/repository.dart';
import 'package:authenticator/storage/account_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support.dart';

/// Run with flutter test tool/verify_apple.dart after a debug macOS build.
/// Link the provider's actual CocoaPod, not the Flutter native asset.
void main() {
  test('the Apple provider opens a Dart vault and reproduces public protocol vectors', () async {
    final directory = await Directory.systemTemp.createTemp(
      'auth-apple-protocol-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final vault = filesFor(directory);
    final store = await vault.open(testKey);
    final repository = AccountRepository(store);
    addTearDown(repository.dispose);
    final account = fixtureAccount('Example', name: 'mira', digits: 8).copyWith(
      website: 'https://example.invalid/login',
      password: 'synthetic',
      favorite: true,
      recoveryCodes: ['recovery'],
      notes: 'unchanged',
    );
    final counter = fixtureAccount(
      'Counter',
      name: 'mira',
      counter: 4,
    ).copyWith(website: 'https://local.invalid', password: 'local');
    store.insertNewBatch({
      'expected': account,
      'counter': counter,
      'subdomain': account.copyWith(
        website: 'https://sub.example.invalid',
        name: 'another',
      ),
      'similar': account.copyWith(
        website: 'https://another-example.invalid',
        name: 'another-2',
      ),
      'insecure': account.copyWith(
        website: 'http://example.invalid',
        name: 'http',
      ),
      'userinfo': account.copyWith(
        website: 'https://other.invalid@example.invalid',
        name: 'userinfo',
      ),
      'labelOnly': account.copyWith(
        website: '',
        issuer: 'example.invalid',
        name: 'another-3',
      ),
    });
    final sent = store.pendingRecords;
    final expectedId = sent.values.firstWhere((r) => r.account == account).id;
    store.reconcile(sent, [
      for (final item in sent.values) ReplicaRecord(item.id, 'base', item.body),
    ]);
    repository.refresh();
    int refreshes = 0;
    repository.addListener(() => refreshes++);
    repository.refreshExternalChanges();
    expect(refreshes, 0);
    final program = '${directory.path}/verify';
    final build = await Process.run('xcrun', [
      'swiftc',
      '-F',
      'build/macos/Build/Products/Debug/SQLCipher',
      '-framework',
      'SQLCipher',
      '-framework',
      'Security',
      'apple/SharedVault.swift',
      'apple/CloudVault.swift',
      'apple/Passkeys.swift',
      'apple/PasskeyArchive.swift',
      'apple/PasskeyCloud.swift',
      'apple/Provider/Login.swift',
      'apple/Provider/ProviderVault.swift',
      'apple/Provider/WebAuthn.swift',
      'apple/Tests/ProtocolChecks.swift',
      '-o',
      program,
    ]);
    expect(build.exitCode, 0, reason: build.stderr as String);
    final result = await Process.run(program, [vault.database.path]);
    expect(result.exitCode, 0, reason: result.stderr as String);
    print(result.stdout);
    repository.refreshExternalChanges();
    repository.refreshExternalChanges();
    expect(refreshes, 1);
    final changed = account.copyWith(password: "new's 🔑");
    expect(repository.get('expected'), changed);
    expect(
      repository.get('counter'),
      counter.copyWith(password: 'local change'),
    );
    final created = Account(
      issuer: 'example.invalid',
      name: "mira'二",
      website: 'https://example.invalid',
      password: 'created',
    );
    expect(repository.values.last, created);
    expect(repository.length, 8);
    final pending = store.pendingRecords;
    expect(pending[expectedId]?.revision, 'base');
    expect(
      pending.values.map((item) => item.account),
      unorderedEquals([changed, created]),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
