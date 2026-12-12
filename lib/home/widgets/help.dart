import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:url_launcher/url_launcher.dart';

import '../../ui/copy.dart';
import '../../ui/design.dart';

final url = Uri.parse('https://github.com/odroe/authenticator/issues');

class const Help({super.key}) extends StatelessWidget {
  Future<void> open(BuildContext context) async {
    try {
      if (await launchUrl(url, mode: .externalApplication)) return;
    } catch (_) {
      // Present the public address when the browser is unavailable.
    }
    if (!context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(context.t('Could not open help', '无法打开帮助页面')),
        content: CopyButton(
          url.toString(),
          context.t('Copy URL', '复制网址'),
          child: Text(url.toString()),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Close', '关闭')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OptionRow(
    CupertinoIcons.question_circle,
    context.t('Help & feedback', '帮助与反馈'),
    subtitle: context.t(
      'Public GitHub issues. Never post credentials or QR codes.',
      '公开的 GitHub 议题，请勿发布凭据或二维码。',
    ),
    action: () => open(context),
  );
}

class const Licenses({super.key}) extends StatefulWidget {
  @override
  State<Licenses> createState() => _LicensesState();
}

class _LicensesState() extends State<Licenses> {
  final entries = LicenseRegistry.licenses.toList();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: entries,
    builder: (context, snapshot) =>
        FormPage(context.t('Open source licenses', '开源许可'), [
          if (!snapshot.hasData)
            const CupertinoActivityIndicator()
          else
            for (final entry in snapshot.data!) ...[
              Heading(entry.packages.join(', ')),
              Text(
                entry.paragraphs.map((p) => p.text).join('\n\n'),
                style: context.caption,
              ),
            ],
        ]),
  );
}
