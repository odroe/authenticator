import 'package:authenticator/entities/account.dart';
import 'package:authenticator/home/account_details.dart';
import 'package:authenticator/home/account_editor.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/home/organize.dart';
import 'package:authenticator/platform/device.dart';
import 'package:authenticator/repository.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  testWidgets(
    'generate a password, copy a recovery code, remove it only after confirmation',
    (tester) async {
      screen(tester, 414, 920);
      final repo = memoryRepository();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        vaultPlatform,
        (call) async {
          if (call.method == 'copy') copied = call.arguments as String;
          return null;
        },
      );
      await tester.pumpWidget(testApp(repo, const HomeScreen()));
      await tapText(tester, 'Add your first account');
      await tapText(tester, 'New login');
      await tester.enterText(field('Service'), 'Example');
      await tester.enterText(field('Username'), 'mira');
      await tester.enterText(field('Website'), 'example.org');
      expect(find.bySemanticsLabel('Password'), findsOneWidget);
      await tapText(tester, 'Generate password');
      await tapText(tester, 'Use password');
      expect(
        tester.widget<CupertinoTextField>(field('Password')).obscureText,
        isTrue,
      );
      await tapText(tester, 'Add recovery codes');
      await tester.enterText(field('Recovery codes'), 'one\none');
      await tester.pumpAndSettle();
      expect(find.text('Remove duplicate recovery codes.'), findsOneWidget);
      await tester.enterText(field('Recovery codes'), 'one\ntwo');
      await tester.pumpAndSettle();
      await tapText(tester, 'Done');
      await tapText(tester, 'Save');
      final current = repo.values.single;
      expect(current.password, hasLength(22));
      expect(current.website, 'https://example.org');
      expect(find.text(current.password), findsNothing);
      await tapText(tester, 'Recovery codes');
      expect(find.text('one'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Copy code 1'));
      await tester.pumpAndSettle();
      expect(copied, 'one');
      expect(repo.values.single.recoveryCodes, ['one', 'two']);
      for (final confirm in [false, true]) {
        await tester.tap(find.text('Mark used').first);
        await tester.pumpAndSettle();
        await tapText(tester, confirm ? 'Mark used' : 'Cancel');
        expect(
          repo.values.single.recoveryCodes,
          confirm ? ['two'] : ['one', 'two'],
        );
      }
      await tapText(tester, 'Mark used');
      await tapText(tester, 'Mark used');
      await tapText(tester, 'Add recovery codes');
      expect(field('Password'), findsNothing);
      await tester.enterText(field('Recovery codes'), 'reissued-1');
      await tester.pumpAndSettle();
      await tapText(tester, 'Save');
      expect(
        repo.values.single,
        current.copyWith(recoveryCodes: ['reissued-1']),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'attaching and removing a code keeps the login and other credentials',
    (tester) async {
      screen(tester, 400, 820);
      final repo = memoryRepository();
      final value = Account(
        issuer: 'Northwind',
        name: 'Mira',
        password: 'synthetic',
        recoveryCodes: ['one'],
      );
      final key = repo.add(value);
      await tester.pumpWidget(testApp(repo, AccountDetails(key)));
      await tapText(tester, 'Add verification code');
      await tapText(tester, 'Paste setup link');
      await tester.enterText(
        field('Setup link'),
        'otpauth://totp/Other:sample?secret=$publicSeed',
      );
      await tapText(tester, 'Review');
      expect(find.textContaining('Northwind · Mira'), findsOneWidget);
      await tapText(tester, 'Save to account');
      expect(repo.get(key), value.withOtp(const Otp(secret: publicSeed)));
      await tapText(tester, 'Remove verification code');
      await tapText(tester, 'Cancel');
      expect(repo.get(key)!.otp, isNotNull);
      await tapText(tester, 'Remove verification code');
      await tapText(tester, 'Remove code');
      expect(repo.get(key), value);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'edits reject blank labels and never infer generator type from a name',
    (tester) async {
      final repo = memoryRepository();
      final item = fixtureAccount('First', name: 'mira', counter: 9);
      final key = repo.add(item);
      await tester.pumpWidget(
        testApp(repo, AccountEditor(entry: AccountEntry(key, item))),
      );
      await tester.enterText(field('Service'), ' ');
      await tester.enterText(field('Username'), ' ');
      await tester.tap(find.text('Save').first);
      await tester.pumpAndSettle();
      expect(find.text('Enter a service or username.'), findsOneWidget);
      await tapText(tester, 'OK');
      expect(repo.get(key), item);
      await tester.enterText(field('Service'), 'Steam');
      await tester.tap(find.text('Save').first);
      await tester.pumpAndSettle();
      expect(repo.get(key), item.copyWith(issuer: 'Steam', name: ''));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'accessible reorder, delete, cancel, undo and expiry preserve the counter',
    (tester) async {
      screen(tester, 390, 820);
      final repo = memoryRepository();
      final a = repo.add(fixtureAccount('First', counter: 3));
      final b = repo.add(fixtureAccount('Second'));
      await tester.pumpWidget(testApp(repo, const HomeScreen()));
      await tester.tap(find.bySemanticsLabel('Reorder accounts'));
      await tester.pumpAndSettle();
      expect(find.byType(OrganizePage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Move #1 First down'));
      await tester.pumpAndSettle();
      expect(repo.items.keys, [b, a]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'First');
      await tapText(tester, 'Delete account');
      await tapText(tester, 'Cancel');
      expect(repo.get(a)!.otp!.counter, 3);
      await tapText(tester, 'Delete account');
      await tapText(tester, 'Delete account');
      expect(repo.get(a), isNull);
      await tester.tap(find.bySemanticsLabel('Undo'));
      await tester.pumpAndSettle();
      expect(repo.items.keys, [b, a]);
      expect(repo.get(a)!.otp!.counter, 3);
      await tapText(tester, 'First');
      await tapText(tester, 'Delete account');
      await tapText(tester, 'Delete account');
      await tester.pump(AccountRepository.undoDuration);
      expect(repo.undoLabel, isNull);
      expect(repo.get(a), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
