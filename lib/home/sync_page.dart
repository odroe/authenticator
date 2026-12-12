import 'package:cupertino_ui/cupertino_ui.dart';

import '../platform/sync.dart';
import '../ui/design.dart';
import 'widgets/conflict.dart';

String syncStatus(BuildContext context, VaultSync sync) {
  if (sync.busy) return context.t('Syncing…', '正在同步…');
  if (sync.error != null)
    return switch (sync.error) {
      'accountChanged' => context.t(
        'Apple Account changed. Sign back in to the original account to resume.',
        'Apple 账户已更换，登录原账户后才能恢复同步。',
      ),
      'signedOut' => context.t(
        'Sign in to iCloud to resume.',
        '请登录 iCloud 后重试。',
      ),
      'missingSyncKey' => context.t(
        'Sync key unavailable. Check iCloud Keychain on a trusted device.',
        '同步密钥不可用。请检查受信任设备上的 iCloud 钥匙串。',
      ),
      'offline' => context.t(
        'Offline. Your changes are saved here.',
        '处于离线状态，更改已保存在本机。',
      ),
      'quota' => context.t(
        'iCloud storage is full. Free up space to resume.',
        'iCloud 储存空间不足，请腾出空间后重试。',
      ),
      'restricted' => context.t(
        'This Apple Account cannot access the vault in iCloud. Check your iCloud permissions.',
        '此 Apple 账户无法访问 iCloud 密码库，请检查 iCloud 权限。',
      ),
      'serviceUnavailable' => context.t(
        'iCloud could not process the request. Your changes are safe on this device. Try again later.',
        'iCloud 暂时无法处理请求。更改已保存在本机，请稍后重试。',
      ),
      _ => context.t(
        'Could not sync. Your local data is available.',
        '无法完成同步，本地数据仍可使用。',
      ),
    };
  if (!sync.enabled) return context.t('Off', '已关闭');
  if (sync.conflicts.isNotEmpty)
    return context.t(
      '${sync.conflicts.length} conflicts to review',
      '有 ${sync.conflicts.length} 处冲突待处理',
    );
  final pending = sync.pending;
  if (pending != 0)
    return context.t('$pending changes pending', '$pending 项更改待同步');
  return context.t('On', '已开启');
}

class const SyncPage(final VaultSync sync, {super.key})
    extends StatelessWidget {
  Future<void> toggle(BuildContext context) async {
    final enabled = sync.enabled;
    final accepted = await context.confirm(
      title: enabled
          ? context.t('Stop syncing this device?', '停止同步此设备？')
          : context.t('Enable iCloud sync?', '启用 iCloud 同步？'),
      detail: enabled
          ? context.t(
              'Entries stay here and in iCloud. Changes made while sync is off will be compared if you turn it back on.',
              '本机与 iCloud 会保留现有条目。再次开启后将核对停用期间的更改。',
            )
          : context.t(
              'Changes and deletions will travel between devices using this Apple Account. A sync key is shared via iCloud Keychain. If you lose access to it, iCloud records alone cannot restore your logins.',
              '更改和删除操作会同步到使用同一 Apple 账户的设备。同步密钥通过 iCloud 钥匙串共享。失去密钥时，仅凭 iCloud 数据无法恢复账号。',
            ),
      action: enabled
          ? context.t('Turn off', '关闭同步')
          : context.t('Enable sync', '启用同步'),
    );
    if (!context.mounted || !accepted) return;
    if (enabled) {
      sync.disable();
    } else {
      await sync.run(enable: true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final last = sync.lastSync?.toString().split('.').first;
      final queued =
          sync.enabled && (sync.error != null || sync.conflicts.isNotEmpty)
          ? sync.pending
          : 0;
      return FormPage(context.t('iCloud sync', 'iCloud 同步'), [
        const SizedBox(height: 12),
        Panel(
          padding: 0,
          child: OptionRow(
            CupertinoIcons.cloud,
            'iCloud',
            subtitle: syncStatus(context, sync),
            trailing: CupertinoSwitch(
              activeTrackColor: context.accent,
              value: sync.enabled,
              onChanged: sync.busy || sync.waiting && !sync.enabled
                  ? null
                  : (_) => toggle(context),
            ),
          ),
        ),
        if (last != null)
          Message(context.t('Last exchange  $last', '上次同步  $last')),
        if (queued > 0)
          Message(context.t('$queued changes pending', '$queued 项更改待同步')),
        if (sync.enabled)
          CupertinoButton(
            onPressed: sync.busy || sync.waiting ? null : () => sync.run(),
            child: Text(context.t('Sync now', '立即同步')),
          ),
        if (sync.conflicts.isNotEmpty) ...[
          Heading(context.t('Resolve conflicts', '解决冲突')),
          for (final conflict in sync.conflicts) ...[
            ConflictCard(sync, conflict, key: ObjectKey(conflict)),
            const SizedBox(height: 12),
          ],
        ],
        Heading(context.t('What syncs', '同步范围')),
        Message(
          context.t(
            'Logins, passwords, time-based codes, recovery codes, notes and favorites are encrypted before transfer. Open the unlocked app to sync automatically. Offline changes wait here and retry.',
            '登录账号、密码、时间型验证码、恢复码、备注与收藏会在上传前加密。打开并解锁应用后自动同步，离线更改会保留在本机并重试。',
          ),
        ),
        Message(
          context.t(
            'HOTP logins, passkeys, list order and app lock stay on this device. Changes and deletions sync too. Keep an independent way to recover each account.',
            'HOTP 账号、通行密钥、列表顺序和应用锁设置仅保存在本机。删除操作也会同步，请保留独立的账号恢复方式。',
          ),
        ),
      ]);
    },
  );
}
