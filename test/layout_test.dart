import 'package:authenticator/entities/account.dart';
import 'package:authenticator/home/account_details.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/home/widgets/navigation.dart';
import 'package:authenticator/repository.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  for (final (width, height, scale, columns) in [
    (320.0, 640.0, 3.2, 1),
    (644.0, 340.0, 1.6, 1),
    (768.0, 1024.0, 1.0, 2),
    (1024.0, 680.0, 1.25, 3),
  ]) {
    testWidgets('vault adapts to $width × $height at $scale× text', (
      tester,
    ) async {
      screen(tester, width, height);
      final repo = memoryRepository();
      final app = AccountScope(
        notifier: repo,
        child: CupertinoApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const HomeScreen(),
        ),
      );
      await tester.pumpWidget(app);
      expect(find.text('Add your first account'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final item = Account(
        issuer: 'International • 设计团队 🪷',
        name: 'arabella@international.example',
        password: 'example',
        otp: const Otp(secret: publicSeed, digits: 8),
        recoveryCodes: ['one'],
      );
      repo.add(item);
      await tester.pumpAndSettle();
      expect(
        find.byType(Sidebar),
        columns == 3 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(AccountDetails),
        columns > 1 ? findsOneWidget : findsNothing,
      );
      if (columns == 1) {
        await tester.scrollUntilVisible(
          find.text(item.issuer),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tapText(tester, item.issuer);
        expect(find.byType(AccountDetails), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.bySemanticsLabel(RegExp('Code [0-9]')),
        180,
        scrollable: find
            .descendant(
              of: find.byType(AccountDetails),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.bySemanticsLabel(RegExp('Code [0-9]')), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
