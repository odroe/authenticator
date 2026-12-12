import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../import/google_migration.dart';
import '../repository.dart';
import '../ui/design.dart';
import 'scan.screen.dart';

class const GoogleImportScreen(final MigrationFragment initial, {super.key})
    extends StatefulWidget {
  @override
  State<GoogleImportScreen> createState() => _GoogleImportScreenState();
}

class _GoogleImportScreenState() extends State<GoogleImportScreen> {
  final batch = MigrationBatch();
  final selected = <int>{};
  List<Account> values = [];
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    accept(widget.initial);
  }

  @override
  void dispose() {
    batch.clear();
    super.dispose();
  }

  bool accept(MigrationFragment fragment) {
    final added = batch.add(fragment);
    if (!batch.complete) return added;
    values = batch.accounts;
    final existing = AccountScope.read(context).values
        .map((e) => e.labels)
        .toSet();
    final counts = <(String, String), int>{};
    for (final value in values) {
      counts[value.labels] = (counts[value.labels] ?? 0) + 1;
    }
    for (final (i, item) in values.indexed) {
      if (!existing.contains(item.labels) && counts[item.labels] == 1)
        selected.add(i);
    }
    return added;
  }

  Future<void> scanNext(QrSource source) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await readQr(context, source);
      if (!mounted || result == null) return;
      if (!accept(parseGoogleMigration(result)))
        error = context.t('This QR code has already been scanned.', '该二维码已扫描。');
    } on FormatException catch (e) {
      if (mounted) error = e.message;
    } catch (_) {
      if (mounted)
        error = context.t('Could not read a single QR code.', '未能识别唯一的二维码。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void save(Set<int> chosen) {
    try {
      AccountScope.read(context).importNew([for (final i in chosen) values[i]]);
      Navigator.pop(context, true);
    } catch (_) {
      setState(
        () => error = context.t(
          'Could not import accounts. Existing entries were not changed.',
          '导入失败，原有账号未更改。',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = AccountScope.of(context).values
        .map((e) => e.labels)
        .toSet();
    final chosen = selected
        .where((i) => !existing.contains(values[i].labels))
        .toSet();
    final labels = chosen.map((i) => values[i].labels).toSet();
    return FormPage(context.t('Import from Google', '从 Google 导入'), [
      if (!batch.complete) ...[
        Heading(
          context.t(
            'Scanned ${batch.received} of ${batch.expected} QR codes',
            '已扫描 ${batch.received} / ${batch.expected} 个二维码',
          ),
        ),
        Message(
          context.t(
            'Scan all codes from the same export before importing.',
            '请扫描同一次导出的所有二维码。',
          ),
        ),
        PrimaryButton(
          context.t('Scan next QR code', '扫描下一个二维码'),
          busy ? null : () => scanNext(.camera),
        ),
        if (!Platform.isAndroid)
          CupertinoButton(
            onPressed: busy ? null : () => scanNext(.image),
            child: Text(context.t('Choose image', '选择图片')),
          ),
        CupertinoButton(
          onPressed: busy ? null : () => scanNext(.link),
          child: Text(context.t('Paste setup link', '粘贴设置链接')),
        ),
      ] else ...[
        Message(
          context.t(
            'Choose accounts to import. Existing entries are skipped. HOTP logins stay on this device.',
            '选择要导入的账号，已有账号将跳过。HOTP 账号只保存在此设备。',
          ),
        ),
        for (final (index, item) in values.indexed) ...[
          Builder(
            builder: (context) {
              final otp = item.otp!;
              final exists = existing.contains(item.labels);
              final other =
                  !chosen.contains(index) && labels.contains(item.labels);
              return MergeSemantics(
                child: Panel(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              item.label,
                              style: context.type(16, weight: .w600),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              [
                                otp.kind,
                                otp.algorithm.name.toUpperCase(),
                                context.t(
                                  '${otp.digits} digits',
                                  '${otp.digits} 位',
                                ),
                                if (otp.counter != null)
                                  context.t(
                                    'Counter ${otp.counter}',
                                    '计数 ${otp.counter}',
                                  ),
                              ].join(' · '),
                              style: context.caption,
                            ),
                            if (exists || other)
                              Message(
                                exists
                                    ? context.t(
                                        'Already exists. Skipped.',
                                        '已存在，跳过。',
                                      )
                                    : context.t(
                                        'Another matching account is selected.',
                                        '已选中另一个同名账号。',
                                      ),
                              ),
                          ],
                        ),
                      ),
                      CupertinoSwitch(
                        value: chosen.contains(index),
                        activeTrackColor: context.accent,
                        onChanged: exists || other
                            ? null
                            : (on) => setState(() {
                                on
                                    ? selected.add(index)
                                    : selected.remove(index);
                              }),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 9),
        ],
        PrimaryButton(
          context.t(
            'Import ${chosen.length} accounts',
            '导入 ${chosen.length} 个账号',
          ),
          chosen.isEmpty ? null : () => save(chosen),
        ),
      ],
      if (error != null) Message(error!, error: true),
    ]);
  }
}
