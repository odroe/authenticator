import 'package:authenticator/entities/account.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/home/widgets/account.card.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('matching uses exact labels while identity survives edits and name collisions', () {
    final repo = memoryRepository();
    final items = [
      fixtureAccount('A'),
      fixtureAccount('A', name: 'null'),
      fixtureAccount('A:B', name: 'C'),
      fixtureAccount('A', name: 'B:C'),
    ];
    final keys = items.map(repo.add).toList();
    expect(keys.toSet(), hasLength(items.length));
    expect(items.map(repo.matchingKey), keys);
    final first = items.first.copyWith(name: 'null');
    repo.replace(keys.first, items.first, first);
    expect(() => repo.matchingKey(first), throwsStateError);
    repo.delete(keys.first, first);
    expect(repo.matchingKey(items[1]), keys[1]);
    repo.undo();
    expect(repo.items.keys, keys);
  });

  test(
    'replacement preserves a historical key regardless of the label encoding',
    () {
      final repo = memoryRepository();
      final old = fixtureAccount('Issuer');
      repo.store.insertNewBatch({
        'Issuer:null': old,
        '["New","user"]': fixtureAccount('Other'),
      });
      repo.refresh();
      final key = repo.matchingKey(old)!;
      expect(key, 'Issuer:null');
      repo.replace(key, old, fixtureAccount('Issuer', digits: 8));
      expect(repo.get(key)!.otp!.digits, 8);
      repo.add(fixtureAccount('New', name: 'user'));
      expect(repo.get('["New","user"]')!.issuer, 'Other');
      expect(repo.length, 3);
    },
  );

  testWidgets(
    'large vault builds visible rows, searches public labels only and resets',
    (tester) async {
      screen(tester, 390, 710);
      final repo = memoryRepository();
      repo.importNew([
        for (var i = 0; i < 150; i++)
          Account(
            issuer: 'Service $i',
            password: 'secret_filter',
            notes: 'secret_filter',
          ),
        Account(
          issuer: '手帳',
          name: 'Mira ✨',
          website: 'https://test.example',
          recoveryCodes: ['secret_filter'],
        ),
      ]);
      await tester.pumpWidget(testApp(repo, const HomeScreen()));
      expect(find.byType(AccountCard).evaluate().length, lessThan(20));
      await tester.drag(find.text('Service 0'), const Offset(0, -620));
      await tester.pumpAndSettle();
      expect(find.text('Service 0'), findsNothing);
      await tester.dragFrom(const Offset(200, 200), const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(CupertinoSearchTextField),
        ' MIRa   手帳 ',
      );
      await tester.pumpAndSettle();
      expect(find.text('手帳'), findsOneWidget);
      expect(find.byType(AccountCard), findsOneWidget);
      await tester.enterText(
        find.byType(CupertinoSearchTextField),
        'test.example',
      );
      await tester.pump();
      expect(find.byType(AccountCard), findsOneWidget);
      await tester.enterText(
        find.byType(CupertinoSearchTextField),
        'secret_filter',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      expect(find.bySemanticsLabel('Reorder accounts'), findsNothing);
      await tapText(tester, 'Clear search');
      expect(find.text('Service 0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
