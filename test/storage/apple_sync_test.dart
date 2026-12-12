import 'dart:async';

import 'package:authenticator/home/sync_page.dart';
import 'package:authenticator/platform/device.dart';
import 'package:authenticator/platform/sync.dart';
import 'package:authenticator/storage/account_codec.dart';
import 'package:authenticator/storage/account_store.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(vaultPlatform, null));

  testWidgets('a CloudKit retry interval survives resume and local edits', (
    tester,
  ) async {
    final repo = memoryRepository();
    final sync = VaultSync(repo, AppleCloud())..start();
    addTearDown(sync.dispose);
    var attempts = 0;
    messenger.setMockMethodCallHandler(vaultPlatform, (call) async {
      if (call.method == 'enroll') return {'owner': 'test', 'replica': 'test'};
      attempts++;
      throw PlatformException(code: 'serviceUnavailable', details: 10.0);
    });
    await sync.run(enable: true);
    expect(sync.waiting, isTrue);
    repo.add(fixtureAccount('Offline'));
    await sync.run();
    await tester.pump(const Duration(seconds: 9));
    expect(attempts, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, 2);
    expect(sync.pending, 1);
    sync.disable();
    expect(sync.waiting, isFalse);
  });

  testWidgets(
    'compare a conflict privately before accepting the cloud version',
    (tester) async {
      screen(tester, 360, 780);
      final repo = memoryRepository();
      final sync = VaultSync(repo, AppleCloud())..start();
      addTearDown(sync.dispose);
      final local = fixtureAccount('Cedar')
          .copyWith(password: 'local draft', recoveryCodes: ['local code']);
      final remote = local.copyWith(
        password: 'remote draft',
        recoveryCodes: ['remote code'],
      );
      final key = repo.add(local);
      final id = repo.store.pendingRecords.keys.single;
      messenger.setMockMethodCallHandler(
        vaultPlatform,
        (call) async => switch (call.method) {
          'enroll' => {'owner': 'test', 'replica': 'test'},
          'sync' => {
            'cursor': 'step',
            'records': [
              {'id': id, 'revision': 'another', 'body': encodeAccount(remote)},
            ],
          },
          _ => throw MissingPluginException(),
        },
      );
      await sync.run(enable: true);
      await tester.pumpWidget(testApp(repo, SyncPage(sync)));
      await tapText(tester, 'Compare versions');
      expect(find.text('local draft'), findsNothing);
      expect(find.text('remote draft'), findsNothing);
      expect(find.text('remote code'), findsNothing);
      final reveal = find.bySemanticsLabel('Show icloud password');
      await tester.ensureVisible(reveal);
      await tester.pumpAndSettle();
      await tester.tap(reveal);
      await tester.pumpAndSettle();
      expect(find.text('remote draft'), findsOneWidget);
      expect(find.text('local draft'), findsNothing);
      await tapText(tester, 'Keep iCloud');
      expect(repo.get(key), local);
      await tapText(tester, 'Keep iCloud');
      expect(repo.get(key), remote);
      expect(repo.items, repo.store.accounts);
      expect(sync.conflicts, isEmpty);
      expect(sync.pending, 0);
      await tester.pumpWidget(const SizedBox());
      sync.disable();
    },
  );

  test('failed enrollment, interrupted exchange and account change never move the cursor or discard local edits', () async {
    final repo = memoryRepository();
    final sync = VaultSync(repo, AppleCloud())..start();
    addTearDown(sync.dispose);
    final suspended = Completer<Map>();
    final started = Completer<void>();
    var error = 'missingSyncKey';
    var enrollments = 0;
    var cancels = 0;
    final owners = <String>{};
    final cursors = <String?>[];
    messenger.setMockMethodCallHandler(vaultPlatform, (call) async {
      switch (call.method) {
        case 'enroll':
          enrollments++;
          if (error == 'missingSyncKey') throw PlatformException(code: error);
          return {'owner': 'original', 'replica': 'id'};
        case 'cancelSync':
          cancels++;
          return null;
        case 'sync':
          final args = call.arguments as Map;
          owners.add(args['owner'] as String);
          cursors.add(args['cursor'] as String?);
          if (error == 'suspend') {
            started.complete();
            return suspended.future;
          }
          if (error.isNotEmpty) throw PlatformException(code: error);
          return {
            'cursor': 'updated',
            'records': [
              for (final row in (args['changes'] as List).cast<Map>())
                {...row, 'revision': 'saved'},
            ],
          };
        default:
          throw MissingPluginException();
      }
    });

    repo.add(fixtureAccount('Example'));
    await sync.run(enable: true);
    expect(sync.enabled, isFalse);
    expect(sync.error, 'missingSyncKey');
    expect(cursors, isEmpty);
    error = 'offline';
    await sync.run(enable: true);
    expect(sync.enabled, isTrue);
    expect(sync.error, 'offline');
    expect(sync.lastSync, isNull);
    expect(sync.pending, 1);
    error = 'suspend';
    final earlier = sync.run();
    await started.future;
    error = 'accountChanged';
    await sync.accountChanged();
    suspended.complete({'cursor': 'stale', 'records': <Map>[]});
    await earlier;
    expect(cancels, 1);
    expect(sync.error, 'accountChanged');
    expect(sync.lastSync, isNull);
    expect(repo.store.setting('cursor'), isNull);
    expect(sync.pending, 1);
    error = '';
    var refreshes = 0;
    repo.addListener(() => refreshes++);
    await sync.run();
    expect(sync.error, isNull);
    expect(sync.lastSync, isNotNull);
    expect(sync.pending, 0);
    await sync.run();
    expect(cursors, [null, null, null, null, 'updated']);
    expect(enrollments, 2);
    expect(owners, {'original'});
    expect(refreshes, 0);
    expect(repo.values.single, fixtureAccount('Example'));
  });
}
