import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/main.dart';
import 'package:authenticator/session.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the native vault can start, close and reopen without bypassing app lock',
    (tester) async {
      for (var launch = 0; launch < 2; launch++) {
        await tester.pumpWidget(const Startup());
        final session = tester
            .widget<SessionScope>(find.byType(SessionScope))
            .notifier!;
        while (session.busy) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pump();
        if (session.policy == .off) {
          expect(session.status, VaultStatus.ready);
          expect(find.byType(HomeScreen), findsOneWidget);
        } else {
          expect(session.status, VaultStatus.locked);
          expect(session.repository, isNull);
          expect(find.byType(HomeScreen), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        expect(session.repository, isNull);
      }
    },
  );
}
