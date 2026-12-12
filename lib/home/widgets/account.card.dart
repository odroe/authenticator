import 'package:cupertino_ui/cupertino_ui.dart';

import '../../entities/account.dart';
import '../../ui/copy.dart';
import '../../ui/design.dart';
import 'code.dart';

/// A local monogram avoids sending the user's site list to a favicon service.
class const Monogram(final String name, {final double size = 44, super.key})
    extends StatelessWidget {
  static const _shades = [
    0xff6457d9,
    0xff147b68,
    0xff206ac0,
    0xffba4c37,
    0xffa43a79,
    0xff8b5729,
    0xff405169,
  ];
  @override
  Widget build(BuildContext context) {
    final hash = name.toLowerCase().runes.fold(
      0,
      (sum, c) => (sum * 31 + c) & 0xffff,
    );
    final base = Color(_shades[hash % _shades.length]);
    final color = context.dark
        ? Color.lerp(base, CupertinoColors.white, .48)!
        : base;
    final glyph = name.trim().characters.firstOrNull?.toUpperCase();
    return ExcludeSemantics(
      child: Container(
        height: size,
        width: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.dark ? .16 : .10),
          borderRadius: BorderRadius.circular(size * .31),
        ),
        child: glyph == null
            ? Icon(CupertinoIcons.lock_fill, color: color)
            : Padding(
                padding: EdgeInsets.all(size * .08),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    glyph,
                    style: context.type(
                      size * .48,
                      color: color,
                      weight: .w700,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class const AccountCard(
  final Account account, {
  super.key,
  final String? accountKey,
  final DateTime Function()? clock,
  final VoidCallback? open,
  final bool selected = false,
  final bool hasPasskey = false,
  final bool showCode = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final code = showCode && account.otp != null;
    final identity = Row(
      children: [
        if (!context.large) ...[
          Stack(
            clipBehavior: Clip.none,
            children: [
              Monogram(account.title),
              if (!showCode && account.otp != null)
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? context.tint : context.surface,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        CupertinoIcons.timer,
                        size: 16,
                        color: context.accent,
                        semanticLabel: account.otp!.kind,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Text(
                account.title,
                style: context.type(16, weight: .w600),
                maxLines: context.large ? 4 : 2,
                overflow: .ellipsis,
              ),
              if (account.subtitle != null || account.website.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  account.subtitle ??
                      Uri.tryParse(account.website)?.host ??
                      account.website,
                  style: context.caption,
                  maxLines: context.large ? 4 : 2,
                  overflow: .ellipsis,
                ),
              ],
            ],
          ),
        ),
        if (hasPasskey)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              CupertinoIcons.person_crop_circle_badge_checkmark,
              size: 18,
              color: context.accent,
              semanticLabel: context.t('Passkey on this device', '此设备上有通行密钥'),
            ),
          ),
        if (account.favorite)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              CupertinoIcons.star_fill,
              size: 16,
              color: const Color(0xffe9971f),
              semanticLabel: context.t('Favorite', '收藏'),
            ),
          ),
      ],
    );
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 155),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: selected ? context.tint : context.surface,
        border: Border.all(
          width: 1,
          color: selected
              ? context.accent.withValues(alpha: .48)
              : context.line,
        ),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: open == null
                    ? identity
                    : CupertinoButton(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                        onPressed: open,
                        child: identity,
                      ),
              ),
              if (account.password.isNotEmpty)
                CopyButton(
                  account.password,
                  context.t(
                    'Copy password for ${account.label}',
                    '复制 ${account.label} 的密码',
                  ),
                  color: context.muted,
                )
              else if (open != null)
                ActionIcon(
                  CupertinoIcons.chevron_right,
                  context.t('Open ${account.label}', '打开 ${account.label}'),
                  open,
                  size: 16,
                ),
            ],
          ),
          if (code) ...[
            const SizedBox(height: 8),
            CodeView(
              account,
              accountKey: accountKey,
              compact: true,
              clock: clock,
            ),
          ] else if (account.password.isEmpty &&
              account.recoveryCodes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              context.t(
                '${account.recoveryCodes.length} recovery codes',
                '${account.recoveryCodes.length} 个恢复码',
              ),
              style: context.caption,
            ),
          ],
        ],
      ),
    );
  }
}
