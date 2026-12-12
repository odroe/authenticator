import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../entities/account.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/copy.dart';
import '../ui/design.dart';
import '../ui/disclosure.dart';
import 'account_editor.dart';
import 'add.dart';
import 'passkeys.dart';
import 'widgets/account.card.dart';
import 'widgets/code.dart';

Future<void> _failed(BuildContext context) => context.alert(
  context.t('Could not save changes', '无法保存更改'),
  context.t(
    'The account may have changed. Reopen it and try again.',
    '账号可能已经发生变化，请重新打开后再试。',
  ),
);

class const AccountDetails(
  final String accountKey, {
  super.key,
  final bool inline = false,
}) extends StatelessWidget {
  Future<void> delete(BuildContext context, Account value) async {
    final repo = AccountScope.read(context);
    final position = repo.items.keys.toList().indexOf(accountKey) + 1;
    final confirm = await context.confirm(
      title: context.t('Delete account?', '删除账号？'),
      detail: context.t(
        '#$position  ${value.label}\n\nThis removes the saved login and its codes, including on synced devices. It does not disable two-factor authentication at the service. Check another way to sign in first.\n\nUndo is available for 12 seconds, until the vault locks, closes or you delete another item.',
        '#$position  ${value.label}\n\n此操作会移除已保存的登录信息和验证码，并影响同步设备。服务端的双重认证仍会启用，请先确认其他登录方式可用。\n\n可在 12 秒内撤销。锁定、退出或再次删除都会提前结束撤销机会。',
      ),
      action: context.t('Delete account', '删除账号'),
      destructive: true,
    );
    if (!confirm || !context.mounted) return;
    try {
      repo.delete(accountKey, value);
      if (!inline) Navigator.popUntil(context, (route) => route.isFirst);
    } catch (_) {
      await context.alert(
        context.t('Account could not be deleted.', '账号删除失败，请重新打开后再试。'),
      );
    }
  }

  void favorite(BuildContext context, Account account) {
    try {
      AccountScope.read(context).replace(
        accountKey,
        account,
        account.copyWith(favorite: !account.favorite),
      );
    } catch (_) {
      _failed(context);
    }
  }

  Future<void> removeOtp(BuildContext context, Account account) async {
    final confirmed = await context.confirm(
      title: context.t('Remove verification code?', '移除验证码？'),
      detail: [
        account.label,
        context.t(
          'This removes the verification key and its settings. Your other credentials stay here. Two-factor authentication stays on at the service. Check another way to sign in first.',
          '此操作会移除验证密钥和相应设置，保留其他凭据。服务端的双重认证仍然开启，请先确认其他登录方式可用。',
        ),
        if (account.otp?.type == .HOTP)
          context.t(
            'Without HOTP, this login becomes eligible for iCloud sync.',
            '移除 HOTP 后，此账号将可以参与 iCloud 同步。',
          )
        else
          context.t(
            'The key is removed on synced devices too.',
            '同步设备上的验证密钥也会被移除。',
          ),
      ].join('\n\n'),
      action: context.t('Remove code', '移除验证码'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      AccountScope.read(context)
          .replace(accountKey, account, account.withOtp(null));
    } catch (_) {
      await _failed(context);
    }
  }

  Future<void> site(BuildContext context, String website) async {
    final uri = Uri.parse(website);
    if (uri.scheme != 'https' || uri.host.isEmpty) return;
    try {
      if (await launchUrl(uri, mode: .externalApplication)) return;
    } catch (_) {
      // The website remains available to copy if no browser can handle it.
    }
    if (context.mounted)
      await context.alert(context.t('Could not open website', '无法打开网站'));
  }

  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final account = repo.get(accountKey);
    if (account == null) {
      return FormPage(context.t('Account', '账号'), [
        Message(context.t('This account is no longer available.', '此账号已移除。')),
      ]);
    }
    final entry = AccountEntry(accountKey, account);
    final otp = account.otp;
    final host = Uri.tryParse(account.website)?.host;
    final session = SessionScope.maybeOf(context);
    final linked =
        session?.passkeys
            .where((p) => p.domain == host && p.username == account.name)
            .toList() ??
        [];
    final actions = Row(
      mainAxisSize: .min,
      children: [
        ActionIcon(
          account.favorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
          account.favorite
              ? context.t('Remove favorite', '取消收藏')
              : context.t('Add favorite', '收藏'),
          () => favorite(context, account),
          color: account.favorite ? const Color(0xffdd8d00) : context.muted,
        ),
        ActionIcon(
          CupertinoIcons.pencil,
          context.t('Edit account', '编辑账号'),
          () => context.showPage<String>(AccountEditor(entry: entry)),
          color: context.accent,
        ),
      ],
    );
    final children = <Widget>[
      if (inline) Align(alignment: Alignment.centerRight, child: actions),
      Center(child: Monogram(account.title, size: 68)),
      const SizedBox(height: 12),
      Text(account.title, style: context.title, textAlign: TextAlign.center),
      if (account.subtitle != null) ...[
        const SizedBox(height: 5),
        Text(
          account.subtitle!,
          style: context.type(16, color: context.muted),
          textAlign: TextAlign.center,
        ),
      ],
      const SizedBox(height: 22),
      if (otp != null) ...[
        Panel(
          color: context.tint,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Text(
                otp.format == .steam
                    ? otp.kind
                    : context.t('Verification code', '验证码'),
                style: context.type(14, weight: .w500, color: context.muted),
              ),
              const SizedBox(height: 6),
              CodeView(account, accountKey: accountKey),
              const SizedBox(height: 6),
              Text(
                [
                  otp.kind,
                  otp.algorithm.name.toUpperCase(),
                  if (otp.type == .TOTP)
                    context.t('${otp.period} sec', '${otp.period} 秒'),
                ].join('  ·  '),
                style: context.caption,
              ),
              if (otp.type == .HOTP)
                Message(
                  context.t(
                    'This login stays on this device to keep its counter in sync with the service.',
                    '为避免计数器与服务端不同步，此账号仅保存在当前设备上。',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
      if ((account.name ?? '').isNotEmpty ||
          account.password.isNotEmpty ||
          account.website.isNotEmpty)
        Panel(
          padding: 6,
          child: Column(
            children: [
              if ((account.name ?? '').isNotEmpty)
                _Value(context.t('Username', '用户名'), account.name!),
              if (account.password.isNotEmpty)
                _Value(
                  context.t('Password', '密码'),
                  account.password,
                  secret: true,
                ),
              if (account.website.isNotEmpty)
                _Value(
                  context.t('Website', '网站'),
                  account.website,
                  action: ActionIcon(
                    CupertinoIcons.arrow_up_right_square,
                    context.t('Open website', '打开网站'),
                    () => site(context, account.website),
                  ),
                ),
            ],
          ),
        ),
      if (linked.isNotEmpty) ...[
        Heading(context.t('Passkeys on this device', '此设备上的通行密钥')),
        for (final item in linked) PasskeyRow(item),
        Message(
          context.t(
            'Passkeys are stored separately. Deleting a login keeps its passkeys.',
            '通行密钥独立保存，删除账号不会删除通行密钥。',
          ),
        ),
      ],
      if (account.recoveryCodes.isNotEmpty) ...[
        const SizedBox(height: 14),
        Panel(
          padding: 0,
          child: OptionRow(
            CupertinoIcons.doc_text,
            context.t('Recovery codes', '恢复码'),
            subtitle: context.t(
              '${account.recoveryCodes.length} remaining',
              '还剩 ${account.recoveryCodes.length} 个',
            ),
            action: () => context.showPage<void>(_RecoveryPage(accountKey)),
          ),
        ),
      ],
      if (account.notes.isNotEmpty) ...[
        Heading(context.t('Notes', '备注')),
        Panel(child: Text(account.notes, style: context.type(16))),
      ],
      Heading(context.t('Manage', '管理')),
      Panel(
        padding: 0,
        child: Column(
          children: [
            OptionRow(
              otp == null
                  ? CupertinoIcons.plus_circle
                  : CupertinoIcons.qrcode_viewfinder,
              otp == null
                  ? context.t('Add verification code', '添加验证码')
                  : context.t('Replace verification code', '更换验证码'),
              action: () => context.showPage<String>(AddPage(target: entry)),
            ),
            if (account.recoveryCodes.isEmpty)
              OptionRow(
                CupertinoIcons.doc_text,
                context.t('Add recovery codes', '添加恢复码'),
                action: () => context.showPage<String>(
                  AccountEditor(entry: entry, addCodes: true),
                ),
              ),
            if (account.password.isEmpty)
              OptionRow(
                CupertinoIcons.lock,
                context.t('Add password', '添加密码'),
                action: () =>
                    context.showPage<String>(AccountEditor(entry: entry)),
              ),
            if (otp != null &&
                (account.password.isNotEmpty ||
                    account.recoveryCodes.isNotEmpty ||
                    account.website.isNotEmpty ||
                    account.notes.isNotEmpty))
              OptionRow(
                CupertinoIcons.minus_circle,
                context.t('Remove verification code', '移除验证码'),
                color: context.danger,
                action: () => removeOtp(context, account),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      CupertinoButton(
        onPressed: () => delete(context, account),
        child: Text(
          context.t('Delete account', '删除账号'),
          style: context.type(16, color: context.danger),
        ),
      ),
    ];
    if (!inline)
      return FormPage(context.t('Account', '账号'), children, trailing: actions);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 610),
        child: ListView(
          key: ValueKey(accountKey),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 96),
          children: children,
        ),
      ),
    );
  }
}

/// Disclosure is independent of copying and expires after 20 seconds.
class const _Value(
  final String label,
  final String value, {
  final bool secret = false,
  final Widget? action,
}) extends StatefulWidget {
  @override
  State<_Value> createState() => _ValueState();
}

class _ValueState() extends State<_Value> with TemporaryDisclosure {
  @override
  void didUpdateWidget(_Value oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) conceal();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = widget.secret && !revealed;
    final contents = Column(
      crossAxisAlignment: .start,
      children: [
        Text(widget.label, style: context.caption),
        const SizedBox(height: 3),
        Text(
          hidden ? '••••••••••' : widget.value,
          style: context.type(16, weight: .w500),
          semanticsLabel: hidden ? context.t('Hidden', '已隐藏') : null,
        ),
      ],
    );
    final controls = Row(
      mainAxisSize: .min,
      children: [
        ?widget.action,
        if (widget.secret)
          ActionIcon(
            hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
            hidden
                ? context.t(
                    'Show ${widget.label.toLowerCase()}',
                    '显示${widget.label}',
                  )
                : context.t(
                    'Hide ${widget.label.toLowerCase()}',
                    '隐藏${widget.label}',
                  ),
            toggleDisclosure,
          ),
        CopyButton(
          widget.value,
          context.t('Copy ${widget.label.toLowerCase()}', '复制${widget.label}'),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
      child: context.large
          ? Column(crossAxisAlignment: .start, children: [contents, controls])
          : Row(
              children: [
                Expanded(child: contents),
                controls,
              ],
            ),
    );
  }
}

class const _RecoveryPage(final String accountKey) extends StatelessWidget {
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
      await _failed(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context).get(accountKey);
    return FormPage(context.t('Recovery codes', '恢复码'), [
      if (account != null) ...[
        Heading(account.label),
        Message(
          context.t(
            'Copy a code to sign in once. Mark it used only after a successful sign-in.',
            '每个恢复码仅可登录一次。请在成功登录后再标记为已使用。',
          ),
        ),
        if (account.recoveryCodes.isEmpty)
          Message(
            context.t(
              'No codes left. Generate new ones at this service.',
              '已无可用恢复码，请在服务端重新生成。',
            ),
          ),
        for (final (i, code) in account.recoveryCodes.indexed) ...[
          Panel(
            padding: 6,
            child: Column(
              crossAxisAlignment: .end,
              children: [
                _Value(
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
