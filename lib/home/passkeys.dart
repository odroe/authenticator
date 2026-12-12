import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../platform/device.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/credential_value.dart';
import '../ui/design.dart';
import 'account_details.dart';
import 'account_editor.dart';

class const PasskeyGuide({super.key, final bool compact = false})
    extends StatelessWidget {
  Future<void> restore(BuildContext context) async {
    final session = SessionScope.maybeOf(context)!;
    try {
      final saved = await vaultPlatform.invokeMethod<bool>('restorePasskey');
      if (saved != true || !context.mounted) return;
      await session.refreshPasskeys();
      if (context.mounted) {
        await context.alert(context.t('Passkey restored', '已恢复通行密钥'));
      }
    } catch (_) {
      if (context.mounted) {
        await context.alert(
          context.t('Unable to restore passkey.', '无法恢复通行密钥。'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    final connected = session?.appleServices == true;
    final available = session?.supportsPasskeys == true;
    if (compact && available) {
      return Panel(
        padding: 0,
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: () => restore(context),
              child: Text(
                context.t('Restore passkey', '恢复通行密钥'),
                style: context.type(15, color: context.accent),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: () => context.showPage<void>(
                FormPage(context.t('Passkeys', '通行密钥'), [const PasskeyGuide()]),
              ),
              child: Text(
                context.t('Setup guide', '设置指南'),
                style: context.type(15, color: context.accent),
              ),
            ),
          ],
        ),
      );
    }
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
          if (available)
            const _AutoFillStatus()
          else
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
                  : context.t(
                      'Passkeys require iOS 17 or macOS 14 or later.',
                      '通行密钥需要 iOS 17、macOS 14 或更高版本。',
                    ),
            ),
          if (available) ...[
            Text(
              context.t(
                'Restore with the same Apple Account and iCloud Keychain, or with your encrypted file and its separate password.',
                '恢复时，请使用相同的 Apple 账户和 iCloud 钥匙串，或选择加密文件并输入单独保管的文件密码。',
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
            Center(
              child: CupertinoButton(
                onPressed: () => restore(context),
                child: Text(context.t('Restore passkey', '恢复通行密钥')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class const _AutoFillStatus() extends StatefulWidget {
  @override
  State<_AutoFillStatus> createState() => _AutoFillStatusState();
}

class _AutoFillStatusState() extends State<_AutoFillStatus> {
  late final AppLifecycleListener _lifecycle;
  late Future<Map<String, dynamic>?> _status;

  @override
  void initState() {
    super.initState();
    _status = read();
    // A system confirmation can briefly make the app inactive. Recheck
    // only after returning from another app, so we keep the prompt's result.
    _lifecycle = AppLifecycleListener(onShow: reload);
  }

  Future<Map<String, dynamic>?> read([String? action]) =>
      vaultPlatform.invokeMapMethod<String, dynamic>('autoFillStatus', action);

  void reload([String? action]) {
    final next = read(action);
    setState(() {
      _status = next;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _status,
    builder: (context, snapshot) {
      if (snapshot.connectionState != .done) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: CupertinoActivityIndicator(),
        );
      }
      final state = snapshot.data;
      if (state == null) {
        return OptionRow(
          CupertinoIcons.arrow_clockwise,
          context.t('Retry AutoFill check', '重新检查自动填充状态'),
          action: reload,
        );
      }
      final suggestions = state['suggestions'] == true;
      final enabled = state['enabled'] == true;
      final indexed = state['indexed'] as int?;
      final total = state['total'] as int? ?? 0;
      return Column(
        crossAxisAlignment: .start,
        children: [
          const SizedBox(height: 12),
          Text(
            suggestions
                ? context.t('System suggestions are on', '系统建议已开启')
                : enabled
                ? context.t('AutoFill is on', '自动填充已开启')
                : context.t('System suggestions unavailable', '系统建议暂不可用'),
            style: context.type(
              15,
              color: suggestions || enabled ? context.green : context.ink,
              weight: .w600,
            ),
          ),
          if (indexed != null && total > 0)
            Text(
              context.t(
                'Passkeys in system suggestions · $indexed / $total',
                '系统已收录 $indexed / $total 把可用通行密钥',
              ),
              style: context.caption,
            ),
          if (!suggestions && state['canRequest'] == true)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => reload('enable'),
              child: Text(context.t('Check and enable AutoFill', '检查并启用自动填充')),
            ),
          if (suggestions && state['current'] != true) ...[
            Message(
              context.t(
                'Suggestions share passkey websites, usernames and identifiers with AutoFill. Private keys stay in Keychain.',
                '更新建议会将通行密钥的网站、用户名和标识符提供给系统自动填充，私钥保留在钥匙串中。',
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => reload('refresh'),
              child: Text(context.t('Refresh passkey suggestions', '更新通行密钥建议')),
            ),
          ],
          Message(
            !suggestions && !enabled
                ? context.t(
                    'Check that Open Authenticator is on in AutoFill settings. Once enabled, you can select it manually even without suggestions.',
                    '请在自动填充设置中确认已启用 Open Authenticator。启用后，即使没有系统建议，也可以从菜单中手动选择。',
                  )
                : context.t(
                    'Create a passkey in the website’s security settings. If no suggestion appears at sign-in, choose Open Authenticator from the AutoFill menu.',
                    '请在网站的安全设置中创建通行密钥。若登录时没有直接建议，可在自动填充菜单中选择 Open Authenticator。',
                  ),
          ),
        ],
      );
    },
  );
}

class const PasskeyRow(
  final Passkey item, {
  super.key,
  final String? origin,
  final bool selected = false,
  final VoidCallback? open,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Panel(
      color: selected ? context.tint : null,
      padding: 0,
      child: OptionRow(
        CupertinoIcons.person_crop_circle_badge_checkmark,
        item.domain,
        subtitle: item.backup == .legacy
            ? context.t(
                '${item.username} · Unavailable',
                '${item.username} · 不可用',
              )
            : item.username,
        action:
            open ??
            () => context.showPage<void>(PasskeyDetails(item, origin: origin)),
      ),
    ),
  );
}

class const PasskeyDetails(
  final Passkey item, {
  super.key,
  final String? origin,
  final bool inline = false,
}) extends StatelessWidget {
  Future<void> remove(BuildContext context) async {
    final session = SessionScope.maybeOf(context)!;
    final confirmed = await context.confirm(
      title: context.t('Delete this passkey?', '删除此通行密钥？'),
      detail: context.t(
        '${item.domain} · ${item.username}\nThis permanently removes the private key from this device. Check another sign-in method first. Website registrations and backup copies remain.',
        '${item.domain} · ${item.username}\n这会永久删除本机私钥。请先确认有其他登录方式，网站上的注册记录与备份副本仍会保留。',
      ),
      action: context.t('Delete passkey', '删除通行密钥'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await session.deletePasskey(item);
      if (!inline && context.mounted) Navigator.pop(context);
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
    final linked = identity == null
        ? const <AccountEntry>[]
        : AccountScope.of(context).entries
              .where((entry) => entry.value.identity == identity)
              .toList();
    final children = <Widget>[
      const SizedBox(height: 18),
      Icon(
        CupertinoIcons.person_crop_circle_badge_checkmark,
        size: 52,
        color: context.accent,
      ),
      const SizedBox(height: 12),
      Text(
        switch (item.backup) {
          .legacy => context.t('Unavailable for AutoFill', '无法用于自动填充'),
          .file => context.t('Encrypted file recovery', '使用加密文件恢复'),
          .iCloud => context.t('iCloud recovery', '使用 iCloud 恢复'),
        },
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
      Message(
        item.backup == .legacy
            ? context.t(
                'This older key has no backup and cannot be used with Apple AutoFill. Check your account on the website, create a new passkey and test it before removing this key.',
                '此旧版密钥没有备份，无法用于 Apple 自动填充。请前往网站核对账号，创建新通行密钥并测试登录后再移除此项。',
              )
            : context.t(
                'Check the website to confirm registration. If creation failed, remove this copy before retrying.',
                '请在网站核对注册状态。如果网站未完成注册，先移除此项再重新创建。',
              ),
      ),
      if (identity != null) ...[
        if (item.backup == .file) _CloudCopy(item, key: ValueKey(item.id)),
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
                  action: () => context.showPage<String>(
                    AccountEditor(identity: identity),
                  ),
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
      ],
      CupertinoButton(
        onPressed: () => remove(context),
        child: Text(
          context.t('Delete passkey', '删除通行密钥'),
          style: context.type(16, color: context.danger),
        ),
      ),
    ];
    return inline ? DetailPane(children) : FormPage(title, children);
  }
}

class const _CloudCopy(final Passkey item, {super.key}) extends StatefulWidget {
  @override
  State<_CloudCopy> createState() => _CloudCopyState();
}

class _CloudCopyState() extends State<_CloudCopy> {
  bool saving = false;
  bool verified = false;

  Future<void> save() async {
    final item = widget.item;
    final accepted = await context.confirm(
      title: context.t('Save an encrypted iCloud copy?', '保存一份 iCloud 加密副本？'),
      detail: context.t(
        '${item.domain} · ${item.username}\nThis uploads one encrypted passkey. Enable iCloud Keychain on your trusted devices for the separate key. Your file and vault sync settings stay unchanged.',
        '${item.domain} · ${item.username}\n仅上传这把通行密钥的加密副本。请先在受信任设备上开启 iCloud 钥匙串以共享独立的解密密钥。原文件和密码库同步设置保持不变。',
      ),
      action: context.t('Save to iCloud', '保存到 iCloud'),
    );
    if (!mounted || !accepted) return;
    setState(() => saving = true);
    try {
      await vaultPlatform.invokeMethod<void>('backupPasskey', item.id);
      if (mounted) verified = true;
    } catch (_) {
      if (mounted) {
        await context.alert(
          context.t('Could not verify the iCloud copy', '未能确认 iCloud 副本'),
          context.t(
            'Your local passkey is unchanged. Check your connection and iCloud Keychain before retrying.',
            '本机通行密钥未改变。请检查网络和 iCloud 钥匙串后重试。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
    padding: 0,
    child: OptionRow(
      verified ? CupertinoIcons.checkmark_circle : CupertinoIcons.cloud_upload,
      verified
          ? context.t('iCloud copy verified', '已验证 iCloud 副本')
          : context.t('Save an iCloud copy', '保存 iCloud 副本'),
      color: verified ? context.green : null,
      action: saving || verified ? null : save,
      trailing: saving ? const CupertinoActivityIndicator() : null,
    ),
  );
}

class const PasskeysPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    return FormPage(context.t('Passkeys & AutoFill', '通行密钥与自动填充'), [
      const PasskeyGuide(),
      if (session?.passkeys.isNotEmpty == true) const SizedBox(height: 16),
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
    ]);
  }
}
