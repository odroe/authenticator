import 'dart:async';
import 'dart:io';

import 'package:authenticator/app.dart';
import 'package:authenticator/home/account_details.dart';
import 'package:authenticator/home/account_editor.dart';
import 'package:authenticator/home/passkeys.dart';
import 'package:authenticator/home/widgets/account.card.dart';
import 'package:authenticator/platform/device.dart';
import 'package:authenticator/session.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture_device.dart';
import 'support.dart';

void main() {
  late Directory dir;
  late FixtureDevice device;
  late VaultSession session;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('session-test-');
    device = FixtureDevice(filesFor(dir));
    session = VaultSession(() async => device);
  });
  tearDown(() async {
    session.dispose();
    await dir.delete(recursive: true);
  });

  test(
    'cold start, cancelled and stale prompts never read the vault key',
    () async {
      await session.start();
      expect(session.status, VaultStatus.locked);
      expect(device.prompts, 0);
      await session.start(reason: 'Unlock');
      expect(session.status, VaultStatus.locked);
      device.prompt = Completer<bool>();
      final unlocking = session.start(reason: 'Unlock');
      await session.start(reason: 'Duplicate');
      expect(device.prompts, 2);
      session.lock();
      device.prompt!.complete(true);
      await unlocking;
      expect(session.repository, isNull);
      expect(device.reads, 0);
    },
  );

  testWidgets('a protected Keychain retry still requires app unlock', (
    tester,
  ) async {
    device.keychainAvailable = false;
    await session.start();
    expect(session.status, VaultStatus.keychainUnavailable);
    device.keychainAvailable = true;
    session.lifecycle(.resumed);
    await tester.pump();
    expect(session.status, VaultStatus.locked);
    expect(device.prompts, 0);
    expect(device.reads, 0);
  });

  testWidgets(
    'timeout dismisses native passkey recovery and discards late results',
    (tester) async {
      const item = Passkey('key', 'a.invalid', 'mira', backup: .file);
      device.keys = [item];
      device.verified = true;
      await tester.runAsync(() => session.start(reason: 'test'));
      device.pendingKeys = Completer();
      final pending = session.refreshPasskeys();
      session.lifecycle(.hidden);
      expect(device.passkeySessionClosed, isFalse);
      await tester.pump(const Duration(minutes: 1));
      expect(device.passkeySessionClosed, isTrue);
      device.pendingKeys!.complete([item]);
      await pending;
      expect(session.status, VaultStatus.locked);
      expect(session.passkeys, isEmpty);
    },
  );

  test('changing the lock policy requires successful verification, including disabling it', () async {
    device.policy = LockAfter.off;
    await session.start();
    expect(await session.changePolicy(.immediately, 'Enable'), isFalse);
    expect(device.policy, LockAfter.off);
    device.verified = true;
    expect(await session.changePolicy(.immediately, 'Enable'), isTrue);
    device.verified = false;
    expect(await session.changePolicy(.off, 'Disable'), isFalse);
    session.lifecycle(.hidden);
    expect(session.status, VaultStatus.locked);
    expect(session.repository, isNull);
  });

  testWidgets(
    'link a device passkey, then remove it without losing the login',
    (tester) async {
      screen(tester, 390, 820);
      final item = Passkey.fromMap({
        'id': 'opaque',
        'domain': 'example.invalid',
        'username': 'mira',
        'backup': 'file',
      });
      device.keys = [item];
      device.verified = true;
      await tester.runAsync(() => session.start(reason: 'test'));
      await tester.pumpWidget(Application(session));
      await tester.pumpAndSettle();
      expect(find.byIcon(CupertinoIcons.trash), findsNothing);
      await tapText(tester, item.domain);
      expect(find.text('Encrypted file recovery'), findsOneWidget);
      await tapText(tester, 'Create linked login');
      expect(field('Username'), findsNothing);
      await tester.enterText(field('Service'), 'Northwind');
      await tester.enterText(field('Password'), 'synthetic');
      await tapText(tester, 'Save');
      final login = session.repository!.values.single;
      expect(login.identity, item.identity);
      expect(find.text('Create linked login'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PasskeyRow), findsNothing);
      expect(find.text('1 item'), findsOneWidget);
      await tapText(tester, 'Northwind');
      expect(find.byType(PasskeyRow), findsOneWidget);
      await tapText(tester, item.domain);
      device.pendingKeys = Completer();
      final pending = session.refreshPasskeys();
      await tapText(tester, 'Delete passkey');
      await tapText(tester, 'Delete passkey');
      device.pendingKeys!.complete([item]);
      await pending;
      await tester.pumpAndSettle();
      expect(find.byType(PasskeyRow), findsNothing);
      expect(session.passkeys, isEmpty);
      expect(session.repository!.values.single, login);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'selected filter stays visible and wide passkey details follow selection',
    (tester) async {
      screen(tester, 340, 720);
      device.keys = const [
        Passkey('first', 'a.invalid', 'mira', backup: .file),
        Passkey('older', 'b.invalid', 'mira'),
      ];
      device.verified = true;
      await tester.runAsync(() => session.start(reason: 'test'));
      await tester.pumpWidget(Application(session));
      await tester.pumpAndSettle();
      final filter = find.text('Passkeys').first;
      final button = tester.widget<CupertinoButton>(
        find.ancestor(of: filter, matching: find.byType(CupertinoButton)),
      );
      button.onPressed!();
      await tester.pumpAndSettle();
      expect(tester.getRect(filter).right, lessThan(340));
      expect(find.byType(PasskeyRow), findsNWidgets(2));
      expect(find.text('Setup guide'), findsOneWidget);
      tester.view.physicalSize = const Size(1040, 720);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PasskeyDetails>(find.byType(PasskeyDetails)).inline,
        isTrue,
      );
      await tapText(tester, 'b.invalid');
      expect(find.text('Unavailable for AutoFill'), findsOneWidget);
      expect(find.text('Create linked login'), findsNothing);
      expect(find.byType(PasskeyRow), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('arrow keys follow filtered logins into standalone passkeys', (
    tester,
  ) async {
    screen(tester, 1040, 560);
    device.keys = const [Passkey('key', 'team.invalid', 'mira', backup: .file)];
    device.verified = true;
    await tester.runAsync(() => session.start(reason: 'test'));
    final repo = session.repository!;
    repo.importNew([
      fixtureAccount('Personal'),
      for (var i = 0; i < 12; i++) fixtureAccount('Team $i'),
    ]);
    await tester.pumpWidget(Application(session));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoSearchTextField), 'team');
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(find.byType(PasskeyDetails), findsOneWidget);
    expect(
      tester.getRect(find.byType(PasskeyRow)).bottom,
      lessThanOrEqualTo(560),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      tester.widget<AccountDetails>(find.byType(AccountDetails)).accountKey,
      repo.items.keys.last,
    );
    final active = find.byWidgetPredicate(
      (w) => w is AccountCard && w.selected,
    );
    expect(tester.getRect(active).top, greaterThanOrEqualTo(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('passkey suggestions are refreshed only by explicit request', (
    tester,
  ) async {
    device.keys = const [Passkey('key', 'a.invalid', 'mira', backup: .file)];
    device.verified = true;
    await tester.runAsync(() => session.start(reason: 'test'));
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <Object?>[];
    messenger.setMockMethodCallHandler(vaultPlatform, (call) async {
      if (call.method != 'autoFillStatus') throw UnsupportedError(call.method);
      actions.add(call.arguments);
      final updated = call.arguments == 'refresh';
      return {
        'suggestions': true,
        'total': 1,
        'indexed': updated ? 1 : 0,
        'current': updated,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(vaultPlatform, null));
    await tester.pumpWidget(
      SessionScope(
        notifier: session,
        child: const CupertinoApp(home: PasskeysPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(actions, [null]);
    expect(find.text('Passkeys in system suggestions · 0 / 1'), findsOneWidget);
    await tapText(tester, 'Refresh passkey suggestions');
    expect(actions, [null, 'refresh']);
    expect(find.text('Passkeys in system suggestions · 1 / 1'), findsOneWidget);
    expect(find.text('Refresh passkey suggestions'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Mac menu respects navigation and Command-L closes the active editor',
    (tester) async {
      device.verified = true;
      await tester.runAsync(() => session.start(reason: 'test'));
      session.repository!.add(fixtureAccount('Northwind', name: 'Mira'));
      await tester.pumpWidget(Application(session));
      await tester.pumpAndSettle();
      PlatformMenuItem menu(String label) => tester
          .widget<PlatformMenuBar>(find.byType(PlatformMenuBar))
          .menus
          .expand((m) => m.descendants)
          .firstWhere((m) => m.label == label);
      final search = menu('Find Account');
      Actions.invoke(
        FocusManager.instance.primaryFocus!.context!,
        search.onSelectedIntent!,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CupertinoSearchTextField>(
              find.byType(CupertinoSearchTextField),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await tester.tap(find.byIcon(CupertinoIcons.pencil));
      await tester.pumpAndSettle();
      expect(menu('Add Account…').onSelectedIntent, isNull);
      expect(menu('Lock Now').onSelected, isNotNull);
      await tester.enterText(field('Username'), 'unsaved');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(session.status, VaultStatus.locked);
      expect(menu('Lock Now').onSelected, isNull);
      expect(find.byType(AccountEditor, skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'privacy cover hides semantics, timeout tears down edits, history, undo and the database',
    (tester) async {
      screen(tester, 390, 840);
      device.verified = true;
      await tester.runAsync(() => session.start(reason: 'test'));
      final repo = session.repository!;
      repo.add(
        fixtureAccount('Example', name: 'mira').copyWith(password: 'demo'),
      );
      final old = fixtureAccount('Deleted');
      repo.delete(repo.add(old), old);
      await tester.pumpWidget(Application(session));
      await tester.pumpAndSettle();
      await tapText(tester, 'Example');
      await tester.tap(find.bySemanticsLabel('Edit account'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Username'), 'unsaved');
      await tester.tap(find.bySemanticsLabel('Show password'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CupertinoTextField>(field('Password')).obscureText,
        isFalse,
      );
      session.lifecycle(.inactive);
      await tester.pump();
      expect(
        find.bySemanticsLabel(RegExp('Example|mira|unsaved')),
        findsNothing,
      );
      expect(session.repository, same(repo));
      session.lifecycle(.resumed);
      await tester.pumpAndSettle();
      expect(find.text('unsaved'), findsOneWidget);
      expect(
        tester.widget<CupertinoTextField>(field('Password')).obscureText,
        isTrue,
      );
      session.lifecycle(.hidden);
      await tester.pump(const Duration(minutes: 1));
      expect(session.status, VaultStatus.locked);
      expect(repo.items, isEmpty);
      expect(repo.undoLabel, isNull);
      expect(() => repo.store.accounts, throwsA(anything));
      session.lifecycle(.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Vault locked'), findsOneWidget);
      expect(find.byType(AccountEditor, skipOffstage: false), findsNothing);
      await tester.runAsync(() => session.start(reason: 'test'));
      await tester.pumpAndSettle();
      expect(find.text('mira'), findsOneWidget);
      expect(find.text('unsaved'), findsNothing);
      expect(session.repository!.undoLabel, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
