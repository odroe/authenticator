import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../platform/device.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/credential_value.dart';
import '../ui/design.dart';
import 'account_details.dart';
import 'account_editor.dart';

class const PasskeyGuide({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    final connected = session?.appleServices == true;
    final available = session?.supportsPasskeys == true;
    return Panel(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Icon(
            CupertinoIcons.person_crop_circle_badge_checkmark,
            size: 32,
            color: context.accent,
          ),
          const SizedBox(height: 14),
          Text(
            context.t('Passkeys on this device', '此设备上的通行密钥'),
            style: context.type(19, weight: .w600),
          ),
          Message(
            !connected
                ? (Platform.isAndroid
                      ? context.t(
                          'This version only provides passkeys on supported Apple devices.',
                          '当前版本仅在受支持的 Apple 设备上提供通行密钥。',
                        )
                      : context.t(
                          'To use AutoFill and passkeys, install a build signed with Apple credential provider and shared Keychain access.',
                          '自动填充和通行密钥需要安装已签名并启用凭据提供程序及共享钥匙串权限的版本。',
                        ))
                : !available
                ? context.t(
                    'Passkeys require iOS 17 or macOS 14 or later.',
                    '通行密钥需要 iOS 17、macOS 14 或更高版本。',
                  )
                : context.t(
                    'Enable Open Authenticator in AutoFill. In the website’s security settings, choose to create a passkey, then select Open Authenticator and verify your identity.',
                    '在系统的自动填充中启用 Open Authenticator。进入网站的安全设置，选择创建通行密钥，再选用 Open Authenticator 并验证身份。',
                  ),
          ),
          if (available) ...[
            Text(
              context.t(
                'The private key stays on this device. Keep another sign-in method before changing devices.',
                '私钥仅保存在此设备。更换设备前，请保留其他登录方式。',
              ),
              style: context.type(14, color: context.ink),
            ),
            const SizedBox(height: 18),
            PrimaryButton(
              context.t('Open AutoFill settings', '打开自动填充设置'),
              () async {
                try {
                  await vaultPlatform.invokeMethod<void>('autoFillSettings');
                } catch (_) {
                  if (context.mounted)
                    await context.alert(
                      context.t(
                        'Search for AutoFill in system settings.',
                        '请在系统设置中搜索“自动填充”。',
                      ),
                    );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

class const PasskeyRow(final Passkey item, {super.key, final String? origin})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Panel(
    padding: 0,
    child: OptionRow(
      CupertinoIcons.person_crop_circle_badge_checkmark,
      item.domain,
      subtitle: item.username,
      action: () =>
          context.showPage<void>(PasskeyDetails(item, origin: origin)),
    ),
  );
}

class const PasskeyDetails(
  final Passkey item, {
  super.key,
  final String? origin,
}) extends StatelessWidget {
  Future<void> remove(BuildContext context) async {
    final session = SessionScope.maybeOf(context)!;
    final confirmed = await context.confirm(
      title: context.t('Delete this passkey?', '删除此通行密钥？'),
      detail: context.t(
        '${item.domain} · ${item.username}\nThis permanently removes this device’s private key. Check another sign-in method first. The registration remains on the website.',
        '${item.domain} · ${item.username}\n这会永久删除此设备上的私钥。请先确认有其他登录方式，网站上的注册记录仍会保留。',
      ),
      action: context.t('Delete passkey', '删除通行密钥'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await session.deletePasskey(item);
      if (context.mounted) Navigator.pop(context);
    } catch (_) {
      if (context.mounted)
        await context.alert(context.t('Passkey was not deleted.', '未删除通行密钥。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context)!;
    final title = context.t('Passkey', '通行密钥');
    if (!session.passkeys.any((p) => p.id == item.id)) {
      return FormPage(title, [
        Message(context.t('This passkey is unavailable.', '此通行密钥暂不可用。')),
        if (session.passkeyError)
          PrimaryButton(context.t('Retry', '重试'), session.refreshPasskeys),
      ]);
    }
    final identity = item.identity;
    final linked = AccountScope.of(context).entries
        .where((entry) => entry.value.identity == identity)
        .toList();
    return FormPage(title, [
      const SizedBox(height: 18),
      Icon(
        CupertinoIcons.person_crop_circle_badge_checkmark,
        size: 52,
        color: context.accent,
      ),
      const SizedBox(height: 12),
      Text(
        context.t('On this device only', '仅限此设备'),
        style: context.type(20, weight: .w600),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 18),
      Panel(
        padding: 6,
        child: Column(
          children: [
            CredentialValue(context.t('Website', '网站'), item.domain),
            CredentialValue(context.t('Username', '用户名'), item.username),
          ],
        ),
      ),
      Heading(context.t('Linked logins', '关联登录账号')),
      Panel(
        padding: 0,
        child: Column(
          children: [
            if (linked.isEmpty)
              OptionRow(
                CupertinoIcons.plus_circle,
                context.t('Create linked login', '创建关联登录账号'),
                subtitle: context.t(
                  'Add a password, codes or notes for this account.',
                  '为此账号补充密码、验证码或备注。',
                ),
                action: () =>
                    context.showPage<String>(AccountEditor(identity: identity)),
              ),
            for (final entry in linked)
              OptionRow(
                CupertinoIcons.lock,
                entry.value.title,
                subtitle: entry.value.subtitle,
                action: entry.key == origin
                    ? () => Navigator.pop(context)
                    : () => context.showPage<void>(AccountDetails(entry.key)),
              ),
          ],
        ),
      ),
      Message(
        context.t(
          'A login with this website and username shows the passkey alongside your other credentials. Keep another sign-in method before changing devices.',
          '网站和用户名相同的登录账号会一并显示此通行密钥。更换设备前，请保留其他登录方式。',
        ),
      ),
      CupertinoButton(
        onPressed: () => remove(context),
        child: Text(
          context.t('Delete passkey', '删除通行密钥'),
          style: context.type(16, color: context.danger),
        ),
      ),
    ]);
  }
}

class const PasskeysPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    return FormPage(context.t('Passkeys', '通行密钥'), [
      if (session?.passkeyError == true) ...[
        Message(
          context.t(
            'Unable to read passkeys. Unlock this device and retry.',
            '无法读取通行密钥。请解锁设备后重试。',
          ),
          error: true,
        ),
        CupertinoButton(
          onPressed: session!.refreshPasskeys,
          child: Text(context.t('Retry', '重试')),
        ),
      ],
      for (final item in session?.passkeys ?? const <Passkey>[]) ...[
        PasskeyRow(item),
        const SizedBox(height: 10),
      ],
      const PasskeyGuide(),
    ]);
  }
}
