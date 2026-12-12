import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../platform/sync.dart';
import '../storage/account_store.dart';
import '../ui/design.dart';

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
  if (sync.pending != 0)
    return context.t(
      '${sync.pending} changes pending',
      '${sync.pending} 项更改待同步',
    );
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
              onChanged: sync.busy ? null : (_) => toggle(context),
            ),
          ),
        ),
        if (last != null)
          Message(context.t('Last exchange  $last', '上次同步  $last')),
        if (sync.enabled)
          CupertinoButton(
            onPressed: sync.busy ? null : () => sync.run(),
            child: Text(context.t('Sync now', '立即同步')),
          ),
        if (sync.conflicts.isNotEmpty) ...[
          Heading(context.t('Resolve conflicts', '解决冲突')),
          for (final conflict in sync.conflicts) ...[
            _Conflict(sync, conflict),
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

class const _Conflict(final VaultSync sync, final SyncConflict conflict)
    extends StatelessWidget {
  Future<void> choose(BuildContext context, bool local) async {
    final action = local
        ? context.t('Keep this device', '保留本机版本')
        : context.t('Keep iCloud', '保留 iCloud 版本');
    final counter = conflict.local?.otp?.type == .HOTP;
    final deleting = local
        ? conflict.local == null
        : conflict.remote.account == null;
    final accepted = await context.confirm(
      title: action,
      detail: counter
          ? local
                ? context.t(
                    'This HOTP login will remain on this device only. Its iCloud version will be deleted.',
                    '此 HOTP 账号将仅保留在此设备，iCloud 中的版本会被删除。',
                  )
                : context.t(
                    'This replaces the local HOTP secret and counter. Check another way to sign in first.',
                    '本机的 HOTP 密钥和计数器将被移除，请先确认其他登录方式可用。',
                  )
          : deleting
          ? context.t(
              'The selected version is a deletion. This removes the other copy.',
              '选中的版本已删除，这会移除另一份记录。',
            )
          : context.t(
              'The other version will be replaced, including its password and recovery codes.',
              '另一版本及其密码和恢复码将被替换。',
            ),
      action: action,
      destructive: true,
    );
    if (!context.mounted || !accepted) return;
    try {
      sync.resolve(conflict, keepLocal: local);
    } catch (_) {
      await context.alert(
        context.t(
          'The versions changed. Sync again before choosing.',
          '版本已更改，请同步后重新选择。',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    String describe(Account? item) => item == null
        ? context.t('Deleted', '已删除')
        : [
            item.label,
            if (item.otp != null) item.otp!.kind,
            context.t(
              '${item.recoveryCodes.length} recovery codes',
              '${item.recoveryCodes.length} 个恢复码',
            ),
          ].join(' · ');
    final a = conflict.local;
    final b = conflict.remote.account;
    final differences = [
      if (a?.password != b?.password) context.t('Password', '密码'),
      if (a?.otp != b?.otp) context.t('Verification code', '验证码'),
      if (a?.website != b?.website) context.t('Website', '网站'),
      if (a?.notes != b?.notes) context.t('Notes', '备注'),
      if (a?.favorite != b?.favorite) context.t('Favorite', '收藏'),
      if (a?.recoveryCodes.join('\n') != b?.recoveryCodes.join('\n'))
        context.t('Recovery codes', '恢复码'),
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Text(context.t('This device', '本机'), style: context.caption),
          Text(describe(a), style: context.type(16, weight: .w600)),
          const SizedBox(height: 14),
          Text('iCloud', style: context.caption),
          Text(describe(b), style: context.type(16, weight: .w600)),
          if (differences.isNotEmpty)
            Message(
              context.t(
                'Different fields — ${differences.join(', ')}',
                '差异项 · ${differences.join('、')}',
              ),
            ),
          Wrap(
            children: [
              CupertinoButton(
                onPressed: sync.busy ? null : () => choose(context, true),
                child: Text(context.t('Keep this device', '保留本机版本')),
              ),
              CupertinoButton(
                onPressed: sync.busy ? null : () => choose(context, false),
                child: Text(context.t('Keep iCloud', '保留 iCloud 版本')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
