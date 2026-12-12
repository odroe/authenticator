import 'dart:io';

import 'package:authenticator/entities/account.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/home/widgets/account.card.dart';
import 'package:authenticator/repository.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('editing and undo preserve identity, slot, HOTP and mixed login fields after reopen', () async {
    final directory = await Directory.systemTemp.createTemp('auth-edit-');
    addTearDown(() => directory.delete(recursive: true));
    final repo = AccountRepository(await openTestStore(directory));
    final mixed = fixtureAccount('First', counter: 4).copyWith(
      password: 'Fixture',
      notes: 'notes',
      recoveryCodes: ['r1', 'r2'],
      website: 'https://example.org',
    );
    final key = repo.add(mixed);
    final second = repo.add(fixtureAccount('Second'));
    final third = repo.add(fixtureAccount('Third'));
    final edited = mixed.copyWith(favorite: true, name: '汉字🔐');
    repo.replace(key, mixed, edited);
    repo.reorder([third, key, second]);
    repo.delete(key, edited);
    repo.undo();
    repo.dispose();
    final reopened = await openTestStore(directory);
    addTearDown(reopened.close);
    expect(reopened.keys, [third, key, second]);
    expect(reopened.get(key), edited);
    expect(reopened.get(second)!.name, isNull);
  });

  testWidgets(
    'invalid imported records do not hide valid nullable or lowercase entries',
    (tester) async {
      screen(tester, 414, 900);
      final repo = memoryRepository()
        ..importNew([
          fixtureAccount('Bad', secret: '!'),
          fixtureAccount('Valid', secret: publicSeed.toLowerCase()),
          fixtureAccount('', name: 'Name only'),
        ]);
      await tester.pumpWidget(testApp(repo, const HomeScreen()));
      expect(find.text('Unable to generate code'), findsOneWidget);
      expect(find.text('Name only'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d{3} \d{3}$')), findsNWidgets(2));
      await tester.enterText(find.byType(CupertinoSearchTextField), 'valid');
      await tester.pump();
      expect(find.text('Valid'), findsOneWidget);
      expect(repo.length, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'updating an entry replaces the old period, format and generator',
    (tester) async {
      Future<void> show(Account value) => tester.pumpWidget(
        CupertinoApp(
          home: AccountCard(
            value,
            key: const ValueKey('same'),
            clock: () => DateTime.fromMillisecondsSinceEpoch(59000),
          ),
        ),
      );
      await show(fixtureAccount('Fixture', period: 60));
      expect(find.text('755 224'), findsOneWidget);
      await show(fixtureAccount('Fixture', digits: 8));
      expect(find.text('9428 7082'), findsOneWidget);
      await show(fixtureAccount('Fixture', counter: 2));
      expect(find.text('359 152'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
