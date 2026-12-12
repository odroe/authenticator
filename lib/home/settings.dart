import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../platform/device.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/design.dart';
import '../ui/mark.dart';
import 'generator.dart';
import 'organize.dart';
import 'passkeys.dart';
import 'sync_page.dart';
import 'widgets/help.dart';

String lockLabel(BuildContext context, LockAfter policy) => switch (policy) {
  .off => context.t('Off', '已关闭'),
  .immediately => context.t('Immediately', '立即'),
  .minute => context.t('After 1 minute', '1 分钟后'),
  .fiveMinutes => context.t('After 5 minutes', '5 分钟后'),
  .fifteenMinutes => context.t('After 15 minutes', '15 分钟后'),
};

class const LockPage({super.key}) extends StatelessWidget {
  Future<void> change(
    BuildContext context,
    VaultSession session,
    LockAfter value,
  ) async {
    try {
      await session.changePolicy(
        value,
        context.t('Change the vault lock setting', '更改应用锁设置'),
      );
    } catch (_) {
      if (context.mounted)
        await context.alert(
          context.t('Could not change app lock', '无法更改应用锁'),
          context.t(
            'Check your device passcode or biometric settings and try again.',
            '请检查设备密码或生物识别设置后再试。',
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context)!;
    return FormPage(context.t('App lock', '应用锁'), [
      Message(
        context.t(
          'Use your device’s screen lock or biometrics when available. You’ll need to verify your identity on every restart. Without a working device unlock method you may lose access.',
          '通过系统提供的设备密码或生物识别验证身份。每次重启应用都需要验证，若无法通过设备验证，可能无法访问密码库。',
        ),
      ),
      Heading(
        Platform.isMacOS
            ? context.t('Lock after switching away', '切换到其他应用时锁定')
            : context.t('Lock after leaving the app', '离开应用后锁定'),
      ),
      Panel(
        padding: 2,
        child: Column(
          children: [
            for (final choice in LockAfter.values)
              Semantics(
                selected: choice == session.policy,
                child: OptionRow(
                  choice == .off
                      ? CupertinoIcons.lock_open
                      : CupertinoIcons.lock,
                  lockLabel(context, choice),
                  action: session.busy || choice == session.policy
                      ? null
                      : () => change(context, session, choice),
                  trailing: choice == session.policy
                      ? Icon(CupertinoIcons.checkmark, color: context.accent)
                      : const SizedBox(width: 20),
                ),
              ),
          ],
        ),
      ),
      if (session.policy != .off) ...[
        const SizedBox(height: 20),
        PrimaryButton(
          context.t('Lock now', '立即锁定'),
          session.lock,
          icon: CupertinoIcons.lock_fill,
        ),
      ],
      Message(
        context.t(
          'Your local vault stays encrypted regardless of this choice. A privacy cover hides the app when inactive.',
          '更改此选项不影响本地加密。应用失去焦点时会隐藏内容。',
        ),
      ),
    ]);
  }
}

class const SettingsPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    final repo = AccountScope.of(context);
    final sync = session?.sync;
    return FormPage(context.t('Settings', '设置'), [
      const SizedBox(height: 8),
      Row(
        children: [
          const VaultMark(size: 50),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  'Open Authenticator',
                  style: context.type(20, weight: .w700),
                ),
                Text(
                  repo.migrated
                      ? context.t(
                          'Migrated and verified on this device',
                          '已在此设备完成加密迁移和验证',
                        )
                      : context.t('Encrypted on this device', '已在此设备加密'),
                  style: context.type(14, color: context.green, weight: .w500),
                ),
              ],
            ),
          ),
        ],
      ),
      if (repo.needsCleanup)
        Message(
          context.t(
            'The encrypted vault is verified. Older unencrypted files still need cleanup. Unlock again to retry.',
            '加密密码库已验证，旧的未加密文件尚未清理完毕。下次解锁时将重试。',
          ),
          error: true,
        ),
      Heading(context.t('Security', '安全')),
      Panel(
        padding: 2,
        child: Column(
          children: [
            if (session != null)
              OptionRow(
                CupertinoIcons.lock_shield,
                context.t('App lock', '应用锁'),
                subtitle: lockLabel(context, session.policy),
                action: () => context.showPage<void>(const LockPage()),
              ),
            OptionRow(
              CupertinoIcons.checkmark_shield,
              context.t('Security review', '安全检查'),
              action: () => context.showPage<void>(const SecurityReview()),
            ),
            if (!Platform.isAndroid)
              OptionRow(
                CupertinoIcons.person_crop_circle_badge_checkmark,
                context.t('Passkeys & AutoFill', '通行密钥与自动填充'),
                action: () => context.showPage<void>(const PasskeysPage()),
              ),
            if (sync != null)
              ListenableBuilder(
                listenable: sync,
                builder: (context, _) => OptionRow(
                  CupertinoIcons.cloud,
                  context.t('iCloud sync', 'iCloud 同步'),
                  subtitle: syncStatus(context, sync),
                  action: () => context.showPage<void>(SyncPage(sync)),
                ),
              )
            else if (!Platform.isAndroid)
              OptionRow(
                CupertinoIcons.cloud,
                context.t('iCloud sync', 'iCloud 同步'),
                subtitle: context.t(
                  'This build has local storage only. iCloud requires a signed build with CloudKit and shared Keychain access.',
                  '当前版本仅使用本机存储。iCloud 需要启用 CloudKit 和共享钥匙串权限的签名版本。',
                ),
              ),
          ],
        ),
      ),
      Heading(context.t('Tools', '工具')),
      Panel(
        padding: 2,
        child: Column(
          children: [
            OptionRow(
              CupertinoIcons.wand_stars,
              context.t('Password generator', '密码生成器'),
              action: () => context.showPage<void>(const GeneratorPage()),
            ),
            if (repo.length > 1)
              OptionRow(
                CupertinoIcons.arrow_up_arrow_down,
                context.t('Reorder accounts', '调整顺序'),
                action: () => context.showPage<void>(const OrganizePage()),
              ),
            const Help(),
            OptionRow(
              CupertinoIcons.doc_plaintext,
              context.t('Open source licenses', '开源许可'),
              action: () => context.showPage<void>(const Licenses()),
            ),
          ],
        ),
      ),
      Message(
        context.t(
          'Keep separate recovery options. Losing this device, its encryption key or app data may prevent access. Only copy secrets into apps you trust.',
          '请保留独立的恢复方式。设备、加密密钥或应用数据丢失时可能无法恢复访问。请只向信任的应用粘贴凭据。',
        ),
      ),
    ]);
  }
}
