import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../platform/device.dart';
import '../ui/design.dart';

String? qrCodeValue(BarcodeCapture capture) {
  for (final barcode in capture.barcodes) {
    if (barcode.format == .qrCode && barcode.rawValue != null) {
      return barcode.rawValue;
    }
  }
  return null;
}

class const ScanScreen({super.key}) extends StatefulWidget {
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState() extends State<ScanScreen> {
  bool completed = false;

  @override
  Widget build(BuildContext context) => PopScope<String>(
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) completed = true;
    },
    child: CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(context.t('Scan QR code', '扫描二维码')),
      ),
      child: SafeArea(
        child: MobileScanner(
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                context.t(
                  'Camera unavailable. Check camera permission or go back to enter a setup key manually.',
                  '相机不可用。请检查相机权限，或返回手动输入密钥。',
                ),
                textAlign: TextAlign.center,
                style: context.type(17),
              ),
            ),
          ),
          onDetect: (capture) {
            if (!mounted ||
                completed ||
                ModalRoute.of(context)?.isCurrent != true)
              return;
            final value = qrCodeValue(capture);
            if (value == null) return;
            completed = true;
            Navigator.of(context).pop(value);
          },
        ),
      ),
    ),
  );
}

enum QrSource() {
  camera,
  image,
  link,
}

Future<String?> readQr(BuildContext context, QrSource source) =>
    switch (source) {
      .camera => context.showPage<String>(const ScanScreen()),
      .image => vaultPlatform.invokeMethod<String>('readQR'),
      .link => context.showPage<String>(const _PastePage()),
    };

class const _PastePage() extends StatefulWidget {
  @override
  State<_PastePage> createState() => _PastePageState();
}

class _PastePageState() extends State<_PastePage> {
  final text = TextEditingController();
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FormPage(context.t('Setup link', '设置链接'), [
        Message(
          context.t(
            'Paste an otpauth or Google Authenticator transfer link here. Treat this link like a password.',
            '请粘贴 otpauth 或 Google 身份验证器迁移链接。请像保护密码一样妥善保管链接。',
          ),
        ),
        Field(
          context.t('Setup link', '设置链接'),
          text,
          obscure: true,
          hint: 'otpauth://…',
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        PrimaryButton(
          context.t('Review', '核对信息'),
          text.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, text.text.trim()),
        ),
      ]);
}
