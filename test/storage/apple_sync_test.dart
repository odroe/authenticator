import 'dart:async';

import 'package:authenticator/platform/device.dart';
import 'package:authenticator/platform/sync.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(vaultPlatform, null));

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
