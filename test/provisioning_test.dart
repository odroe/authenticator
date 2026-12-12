import 'dart:convert';
import 'dart:typed_data';

import 'package:authenticator/entities/account_code.dart';
import 'package:authenticator/entities/parse_account.dart';
import 'package:authenticator/home/home.screen.dart';
import 'package:authenticator/home/add.dart';

import 'support.dart';

import 'package:base32/base32.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class FakeScanner() extends MobileScannerPlatform {
  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const SizedBox();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.off,
        size: Size(400, 400),
      );
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<void> updateScanWindow(Rect? window) async {}
}

void main() {
  const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
  test('HOTP matches RFC 4226 counter 1', () {
    final account = parseAccount(
      'otpauth://hotp/Acme:user?secret=$secret&counter=1',
    );
    expect(accountCode(account), '287082');
  });
  test('QR and manual entry produce equivalent configuration', () {
    final scanned = parseAccount(
      'otpauth://hotp/Acme:user?secret=$secret&counter=5&algorithm=SHA512&digits=7',
    );
    final manual = accountFromFields(
      type: .HOTP,
      issuer: 'Acme',
      name: 'user',
      secret: secret,
      counter: '5',
      algorithm: 'SHA512',
      digits: '7',
    );
    expect(accountCode(scanned), accountCode(manual));
    expect(scanned, manual);
  });
  test(
    'TOTP uses the instant and advances precisely at the period boundary',
    () {
      final a = parseAccount('otpauth://totp/Acme?secret=$secret&digits=8');
      final before = DateTime.fromMillisecondsSinceEpoch(59999, isUtc: true);
      final at = DateTime.fromMillisecondsSinceEpoch(60000, isUtc: true);
      expect(accountCode(a, at: before), '94287082');
      expect(accountCode(a, at: at), '37359152');
      expect(accountCode(a, at: at.toLocal()), accountCode(a, at: at));
    },
  );
  test('TOTP supports RFC timestamps beyond 2038', () {
    final account = parseAccount('otpauth://totp/Acme?secret=$secret&digits=8');
    expect(
      accountCode(
        account,
        at: DateTime.fromMillisecondsSinceEpoch(
          20000000000 * 1000,
          isUtc: true,
        ),
      ),
      '65353130',
    );
  });
  for (final (algorithm, key, expected) in [
    ('SHA1', '12345678901234567890', '94287082'),
    ('SHA256', '12345678901234567890123456789012', '46119246'),
    (
      'SHA512',
      '1234567890123456789012345678901234567890123456789012345678901234',
      '90693936',
    ),
  ]) {
    test('TOTP $algorithm matches RFC 6238 at 59 seconds', () {
      final encoded = base32.encode(Uint8List.fromList(ascii.encode(key)));
      final account = parseAccount(
        'otpauth://totp/Acme?secret=$encoded&algorithm=$algorithm&digits=8',
      );
      expect(
        accountCode(
          account,
          at: DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true),
        ),
        expected,
      );
    });
  }

  testWidgets(
    'manual HOTP preview, counter confirmation and cancelled replacement',
    (tester) async {
      screen(tester, 320, 640);
      final repo = memoryRepository();
      await tester.pumpWidget(testApp(repo, const HomeScreen()));
      await tapText(tester, 'Add your first account');
      await tapText(tester, 'Enter manually');
      await tapText(tester, 'HOTP');
      await tester.enterText(field('Service / issuer'), 'Acme');
      await tester.enterText(field('Base32 secret'), secret);
      await tester.enterText(field('Initial counter'), '1');
      await tapText(tester, 'Code settings');
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.enterText(field('Digits (6–8)'), '8');
      await tapText(tester, 'Review');
      expect(find.text('Review account'), findsOneWidget);
      expect(repo.length, 0);
      await tapText(tester, 'Add');
      expect(repo.length, 1);
      expect(find.text('9428 7082'), findsOneWidget);
      await tapText(tester, 'Next code');
      expect(find.text('Advance counter?'), findsOneWidget);
      expect(repo.values.single.otp!.counter, 1);
      await tapText(tester, 'Next code');
      expect(repo.values.single.otp!.counter, 2);
      expect(accountCode(repo.values.single), '37359152');
      await tester.scrollUntilVisible(
        find.text('Replace verification code'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tapText(tester, 'Replace verification code');
      await tapText(tester, 'Enter manually');
      await tester.enterText(field('Base32 secret'), secret);
      await tapText(tester, 'Review');
      await tapText(tester, 'Save to account');
      await tapText(tester, 'Cancel');
      expect(repo.length, 1);
      expect(repo.values.single.otp!.counter, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'scan previews cancel and preserve the QR configuration on accept',
    (tester) async {
      final repo = memoryRepository();
      final old = MobileScannerPlatform.instance;
      MobileScannerPlatform.instance = FakeScanner();
      addTearDown(() => MobileScannerPlatform.instance = old);
      await tester.pumpWidget(testApp(repo, const AddPage()));
      for (final accept in [false, true]) {
        await tapText(tester, 'Scan QR code');
        tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
          const BarcodeCapture(
            barcodes: [
              Barcode(
                format: BarcodeFormat.qrCode,
                rawValue:
                    'otpauth://totp/Acme:user?secret=$secret&algorithm=SHA256&digits=8&period=60',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Review account'), findsOneWidget);
        expect(repo.length, 0);
        if (accept) {
          await tapText(tester, 'Add');
        } else {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
      }
      expect(repo.values.single.otp!.algorithm.name, 'sha256');
      expect(repo.values.single.otp!.period, 60);
      expect(repo.values.single.otp!.digits, 8);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
