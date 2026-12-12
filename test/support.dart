import 'dart:io';

import 'package:authenticator/entities/account.dart';
import 'package:authenticator/repository.dart';
import 'package:authenticator/storage/account_store.dart';
import 'package:authenticator/storage/legacy_source.dart';
import 'package:authenticator/storage/vault_files.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:authenticator/ui/design.dart';

const testKey =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const publicSeed = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

Account fixtureAccount(
  String issuer, {
  String? name,
  int? counter,
  int digits = 6,
  int period = 30,
  String secret = publicSeed,
}) => Account(
  issuer: issuer,
  name: name,
  otp: Otp(
    type: counter == null ? .TOTP : .HOTP,
    counter: counter,
    digits: digits,
    period: period,
    secret: secret,
  ),
);

VaultFiles filesFor(Directory directory) => VaultFiles(
  Directory('${directory.path}/protected'),
  LegacySource(directory),
);

Future<AccountStore> openTestStore(Directory directory) =>
    filesFor(directory).open(testKey);

Database rawDatabase(Directory directory) {
  final database = sqlite3.open(filesFor(directory).database.path);
  database.execute('''PRAGMA key = "x'$testKey'"''');
  return database;
}

Widget testApp(AccountRepository repo, Widget home) => AccountScope(
  notifier: repo,
  child: CupertinoApp(home: home),
);

AccountRepository memoryRepository() {
  final repo = AccountRepository(
    AccountStore.open(':memory:', testKey, create: true),
  );
  addTearDown(repo.dispose);
  return repo;
}

Finder field(String label) => find.descendant(
  of: find.widgetWithText(Field, label),
  matching: find.byType(CupertinoTextField),
);

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void screen(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
