import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../entities/account.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/credential_value.dart';
import '../ui/design.dart';
import 'account_editor.dart';
import 'add.dart';
import 'passkeys.dart';
import 'recovery.dart';
import 'widgets/account.card.dart';
import 'widgets/code.dart';

class const AccountDetails(
  final String accountKey, {
  super.key,
  final bool inline = false,
}) extends StatelessWidget {
  Future<void> delete(
    BuildContext context,
    Account value, {
    required bool hasPasskey,
  }) async {
    final repo = AccountScope.read(context);
    final position = repo.items.keys.toList().indexOf(accountKey) + 1;
    final confirm = await context.confirm(
      title: context.t('Delete account?', '删除账号？'),
      detail: [
        '#$position  ${value.label}',
        if (value.otp?.type == .HOTP)
          context.t(
            'This removes the login and its HOTP counter from this device.',
            '此操作会从本机移除登录信息和 HOTP 计数器。',
          )
        else
          context.t(
            'This removes the saved login and its codes, including on synced devices.',
            '此操作会移除登录信息和已存的验证码、恢复码，并影响同步设备。',
          ),
        if (hasPasskey)
          context.t('Linked passkeys stay on this device.', '本机的关联通行密钥会保留。'),
        if (value.otp != null)
          context.t(
            'Two-factor authentication stays on at the service. Check another way to sign in first.',
            '服务端的双重认证仍会启用，请先确认其他登录方式可用。',
          ),
        context.t(
          'Undo is available for 12 seconds, until the vault locks, closes or you delete another item.',
          '可在 12 秒内撤销。锁定、退出或再次删除都会提前结束撤销机会。',
        ),
      ].join('\n\n'),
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
      context.saveFailed();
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
      await context.saveFailed();
    }
  }

  Future<void> site(BuildContext context, String website) async {
    final uri = loginWebsite(website);
    if (uri == null) return;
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
    final session = SessionScope.maybeOf(context);
    final identity = session?.passkeys.isNotEmpty == true
        ? account.identity
        : null;
    final linked =
        session?.passkeys
            .where((p) => identity != null && p.identity == identity)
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
    final labels = Column(
      crossAxisAlignment: inline ? .start : .center,
      children: [
        Text(
          account.title,
          style: inline
              ? context.type(22, weight: .w700, spacing: -.5)
              : context.title,
          textAlign: inline ? .start : .center,
        ),
        if (account.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            account.subtitle!,
            style: context.type(inline ? 14 : 16, color: context.muted),
            textAlign: inline ? .start : .center,
          ),
        ],
      ],
    );
    final children = <Widget>[
      if (inline) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Monogram(account.title, size: 48),
            const SizedBox(width: 12),
            Expanded(child: labels),
            actions,
          ],
        ),
      ] else ...[
        Center(child: Monogram(account.title, size: 68)),
        const SizedBox(height: 12),
        labels,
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
                CredentialValue(context.t('Username', '用户名'), account.name!),
              if (account.password.isNotEmpty)
                CredentialValue(
                  context.t('Password', '密码'),
                  account.password,
                  secret: true,
                ),
              if (account.website.isNotEmpty)
                CredentialValue(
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
        for (final (i, item) in linked.indexed) ...[
          if (i != 0) const SizedBox(height: 8),
          PasskeyRow(item, origin: accountKey),
        ],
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
            action: () => context.showPage<void>(RecoveryPage(accountKey)),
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
                action: () => editRecoveryCodes(context, entry),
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
        onPressed: () =>
            delete(context, account, hasPasskey: linked.isNotEmpty),
        child: Text(
          context.t('Delete account', '删除账号'),
          style: context.type(16, color: context.danger),
        ),
      ),
    ];
    if (!inline)
      return FormPage(context.t('Account', '账号'), children, trailing: actions);
    return DetailPane(children);
  }
}
