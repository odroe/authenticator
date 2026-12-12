import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../repository.dart';
import '../ui/credential_value.dart';
import '../ui/design.dart';

Future<void> editRecoveryCodes(BuildContext context, AccountEntry entry) =>
    context.showPage<List<String>>(
      RecoveryEditor(
        entry.value.recoveryCodes,
        label: entry.value.label,
        entry: entry,
      ),
    );

/// A login draft receives only the edited list. Existing accounts can also
/// save directly using the exact version shown when this page was opened.
class const RecoveryEditor(
  final List<String> original, {
  required final String label,
  final AccountEntry? entry,
  super.key,
}) extends StatefulWidget {
  @override
  State<RecoveryEditor> createState() => _RecoveryEditorState();
}

class _RecoveryEditorState() extends State<RecoveryEditor> {
  late final codes = TextEditingController(text: widget.original.join('\n'));

  @override
  void dispose() {
    codes.dispose();
    super.dispose();
  }

  Future<void> save(List<String> values) async {
    final entry = widget.entry;
    if (entry != null) {
      if (!values.toSet().containsAll(widget.original)) {
        final confirmed = await context.confirm(
          title: context.t('Replace saved recovery codes?', '替换已存恢复码？'),
          detail: context.t(
            'Removed codes for ${widget.label} will also disappear on synced devices. Keep a working sign-in method.',
            '删除的 ${widget.label} 恢复码也会从同步设备上移除。请确认其他登录方式可用。',
          ),
          action: context.t('Save changes', '保存更改'),
          destructive: true,
        );
        if (!confirmed || !mounted) return;
      }
      try {
        AccountScope.read(context).replace(
          entry.key,
          entry.value,
          entry.value.copyWith(recoveryCodes: values),
        );
      } catch (_) {
        return context.saveFailed();
      }
    }
    Navigator.pop(context, values);
  }

  @override
  Widget build(BuildContext context) {
    final values = codes.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final duplicate = values.toSet().length != values.length;
    final title = widget.entry == null
        ? context.t('Done', '完成')
        : context.t('Save', '保存');
    final submit = duplicate || (values.isEmpty && widget.original.isEmpty)
        ? null
        : () => save(values);
    return FormPage(
      context.t('Recovery codes', '恢复码'),
      [
        if (widget.label.isNotEmpty) Heading(widget.label),
        Message(
          context.t(
            'Enter unused codes from the service, one per line. Keep an independent copy somewhere safe.',
            '每行填写一个网站或应用提供的未使用恢复码。请另存一份到安全的地方。',
          ),
        ),
        Field(
          context.t('Recovery codes', '恢复码'),
          codes,
          lines: 5,
          autofocus: true,
          hint: context.t('One unused code per line', '每行一个未使用的恢复码'),
          onChanged: (_) => setState(() {}),
        ),
        Message(
          duplicate
              ? context.t('Remove duplicate recovery codes.', '请移除重复的恢复码。')
              : context.t(
                  'Codes entered  ·  ${values.length}',
                  '已输入 ${values.length} 个恢复码',
                ),
          error: duplicate,
        ),
        PrimaryButton(title, submit),
      ],
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: submit,
        child: Text(title),
      ),
    );
  }
}

class const RecoveryPage(final String accountKey) extends StatelessWidget {
  Future<void> use(BuildContext context, Account expected, int index) async {
    final confirmed = await context.confirm(
      title: context.t(
        'Mark code ${index + 1} as used?',
        '标记第 ${index + 1} 个恢复码为已使用？',
      ),
      detail: context.t(
        'Only do this after ${expected.title} accepts the code. It will be removed from this vault and synced devices.',
        '请在 ${expected.title} 接受恢复码后再操作。该码将从密码库和同步设备中移除。',
      ),
      action: context.t('Mark used', '标记已使用'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final updated = expected.recoveryCodes.toList()..removeAt(index);
      AccountScope.read(context).replace(
        accountKey,
        expected,
        expected.copyWith(recoveryCodes: updated),
      );
    } catch (_) {
      await context.saveFailed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context).get(accountKey);
    return FormPage(context.t('Recovery codes', '恢复码'), [
      if (account != null) ...[
        Heading(account.label),
        if (account.recoveryCodes.isEmpty) ...[
          Message(
            context.t(
              'No codes left. Generate a new set in the security settings at ${account.title}, then save them here.',
              '恢复码已用完。请先在 ${account.title} 的安全设置中生成一组新恢复码，再保存到这里。',
            ),
          ),
          PrimaryButton(
            context.t('Add recovery codes', '添加恢复码'),
            () => editRecoveryCodes(context, AccountEntry(accountKey, account)),
          ),
        ] else ...[
          Message(
            context.t(
              'Copy a code to sign in once. Mark it used only after a successful sign-in.',
              '每个恢复码仅可登录一次。请在成功登录后再标记为已使用。',
            ),
          ),
          CupertinoButton(
            onPressed: () =>
                editRecoveryCodes(context, AccountEntry(accountKey, account)),
            child: Text(context.t('Edit recovery codes', '编辑恢复码')),
          ),
        ],
        for (final (i, code) in account.recoveryCodes.indexed) ...[
          Panel(
            padding: 6,
            child: Column(
              crossAxisAlignment: .end,
              children: [
                CredentialValue(
                  context.t('Code ${i + 1}', '恢复码 ${i + 1}'),
                  code,
                  secret: true,
                ),
                CupertinoButton(
                  onPressed: () => use(context, account, i),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(context.t('Mark used', '标记已使用')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ] else
        Message(context.t('Account unavailable', '此账号已移除')),
    ]);
  }
}
