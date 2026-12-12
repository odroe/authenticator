import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../entities/account.dart';
import '../../platform/sync.dart';
import '../../storage/account_store.dart';
import '../../ui/credential_value.dart';
import '../../ui/design.dart';
import 'code.dart';

class const ConflictCard(
  final VaultSync sync,
  final SyncConflict conflict, {
  super.key,
}) extends StatefulWidget {
  @override
  State<ConflictCard> createState() => _ConflictCardState();
}

class _ConflictCardState() extends State<ConflictCard> {
  bool expanded = false;

  Future<void> choose(BuildContext context, bool local) async {
    final conflict = widget.conflict;
    final action = local
        ? context.t('Keep this device', '保留本机版本')
        : context.t('Keep iCloud', '保留 iCloud 版本');
    final counter = conflict.local?.otp?.type == .HOTP;
    final deleting = local ? conflict.local == null : conflict.incoming == null;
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
      widget.sync.resolve(conflict, keepLocal: local);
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
    final a = widget.conflict.local;
    final b = widget.conflict.incoming;
    final codesChanged = !listEquals(
      a?.recoveryCodes ?? const [],
      b?.recoveryCodes ?? const [],
    );
    final fields = [
      if ((a?.password ?? '') != (b?.password ?? ''))
        context.t('Password', '密码'),
      if (a?.otp != b?.otp) context.t('Verification code', '验证码'),
      if ((a?.website ?? '') != (b?.website ?? '')) context.t('Website', '网站'),
      if ((a?.notes ?? '') != (b?.notes ?? '')) context.t('Notes', '备注'),
      if ((a?.favorite ?? false) != (b?.favorite ?? false))
        context.t('Favorite', '收藏'),
      if (codesChanged) context.t('Recovery codes', '恢复码'),
    ];
    Widget version(String source, Account? item, Account? other) => Column(
      crossAxisAlignment: .stretch,
      children: [
        Text(source, style: context.caption),
        Text(
          item?.label ?? context.t('Deleted', '已删除'),
          style: context.type(16, weight: .w600),
        ),
        if (expanded && item != null) ...[
          if (item.website.isNotEmpty && item.website != other?.website)
            Text(item.website, style: context.type(15)),
          if (item.favorite != (other?.favorite ?? false))
            Text(
              item.favorite
                  ? context.t('Favorite', '已收藏')
                  : context.t('Not a favorite', '未收藏'),
              style: context.caption,
            ),
          if (item.password.isNotEmpty && item.password != other?.password)
            CredentialValue(
              context.t('$source password', '${source}密码'),
              item.password,
              secret: true,
            ),
          if (item.otp case final otp? when otp != other?.otp) ...[
            const SizedBox(height: 10),
            Text(
              [
                otp.kind,
                otp.algorithm.name.toUpperCase(),
                if (otp.type == .TOTP)
                  context.t('${otp.period} sec', '${otp.period} 秒'),
              ].join(' · '),
              style: context.caption,
            ),
            CodeView(item, compact: true),
          ],
          if (item.notes.isNotEmpty && item.notes != other?.notes)
            CredentialValue(
              context.t('$source notes', '${source}备注'),
              item.notes,
              secret: true,
            ),
          if (codesChanged)
            for (final (index, value) in item.recoveryCodes.indexed)
              CredentialValue(
                context.t(
                  '$source recovery code ${index + 1}',
                  '${source}恢复码 ${index + 1}',
                ),
                value,
                secret: true,
              ),
        ],
      ],
    );

    return Panel(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          version(context.t('This device', '本机'), a, b),
          const SizedBox(height: 14),
          version('iCloud', b, a),
          if (fields.isNotEmpty) ...[
            if (!expanded)
              Message(
                context.t(
                  'Different fields — ${fields.join(', ')}',
                  '差异项 · ${fields.join('、')}',
                ),
              ),
            if (expanded && codesChanged)
              Message(
                context.t(
                  'Check which codes are still valid with the service before choosing.',
                  '选择前请先向服务方核对哪些恢复码仍可使用。',
                ),
              ),
            CupertinoButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(
                expanded
                    ? context.t('Hide differences', '收起差异')
                    : context.t('Compare versions', '比较版本'),
              ),
            ),
          ],
          Wrap(
            alignment: .spaceEvenly,
            children: [
              CupertinoButton(
                onPressed: widget.sync.busy
                    ? null
                    : () => choose(context, true),
                child: Text(context.t('Keep this device', '保留本机版本')),
              ),
              CupertinoButton(
                onPressed: widget.sync.busy
                    ? null
                    : () => choose(context, false),
                child: Text(context.t('Keep iCloud', '保留 iCloud 版本')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
