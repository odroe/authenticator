import 'dart:io';
import 'dart:ui' as ui;

import 'package:authenticator/entities/account.dart';
import 'package:authenticator/home/account_details.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/repository.dart';
import 'package:authenticator/platform/device.dart';
import 'package:authenticator/session.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/fixture_device.dart';
import '../test/support.dart' show filesFor, publicSeed;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'desktop selection and keyboard search use an isolated synthetic vault',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('desktop-vault-');
      addTearDown(() => dir.delete(recursive: true));
      final device = FixtureDevice(filesFor(dir))
        ..verified = true
        ..keys = const [
          Passkey(
            'northwind',
            'northwind.example',
            'mira@example.net',
            backup: .file,
          ),
          Passkey(
            'atlas',
            'atlasstudio.example',
            'mira@studio.example',
            backup: .iCloud,
          ),
        ];
      final session = VaultSession(() async => device);
      addTearDown(session.dispose);
      await session.start(reason: 'test');
      final repo = session.repository!;
      final accounts = [
        'Northwind',
        'Atlas Studio',
        'Cedar Bank',
        'Kite',
        'Radio Garden',
        'Linear Notes',
        'Orchid',
      ];
      repo.importNew([
        for (final (i, label) in accounts.indexed)
          Account(
            issuer: label,
            name: i == 1 || i == 3 ? 'mira@studio.example' : 'mira@example.net',
            website:
                'https://${label.toLowerCase().replaceAll(' ', '')}.example',
            password: i == 3 ? '' : 'sample-value-$i',
            favorite: i < 2,
            otp: i.isEven ? const Otp(secret: publicSeed) : null,
            recoveryCodes: i < 3
                ? ['demo-1', 'demo-2', 'demo-3', 'demo-4']
                : const [],
          ),
      ]);
      final root = GlobalKey();
      for (final mode in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          RepaintBoundary(
            key: root,
            child: SessionScope(
              notifier: session,
              child: AccountScope(
                notifier: repo,
                child: CupertinoApp(
                  key: ValueKey(mode),
                  debugShowCheckedModeBanner: false,
                  theme: CupertinoThemeData(brightness: mode),
                  localizationsDelegates: const [
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  locale: Locale(mode == Brightness.light ? 'en' : 'zh'),
                  supportedLocales: const [Locale('en'), Locale('zh')],
                  home: const HomeScreen(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (find.byType(AccountDetails).evaluate().isEmpty) {
          // A smaller window uses the same detail route as a phone.
          await tester.tap(find.text('Northwind'));
          await tester.pumpAndSettle();
          expect(find.byType(AccountDetails), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else {
          expect(
            tester
                .widget<AccountDetails>(find.byType(AccountDetails))
                .accountKey,
            repo.items.keys.first,
          );
          if (const bool.fromEnvironment('CAPTURE_PREVIEWS')) {
            final boundary =
                root.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1.5);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              '${Directory.systemTemp.path}/vault-${mode.name}.png',
            );
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
            debugPrint('Saved synthetic preview ${file.path}');
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<AccountDetails>(find.byType(AccountDetails))
                .accountKey,
            repo.items.keys.elementAt(1),
          );
        }
        final mod = Platform.isMacOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(mod);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(mod);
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
        await tester.enterText(find.byType(CupertinoSearchTextField), 'cedar');
        await tester.pumpAndSettle();
        expect(find.text('Cedar Bank'), findsWidgets);
        expect(find.text('Atlas Studio'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
}
