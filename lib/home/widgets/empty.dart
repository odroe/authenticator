import 'package:cupertino_ui/cupertino_ui.dart';

import '../../session.dart';
import '../../ui/design.dart';
import '../../ui/mark.dart';

class const Welcome(
  final VoidCallback add,
  final VoidCallback scan, {
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 410),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: .min,
          children: [
            const _Illustration(),
            const SizedBox(height: 18),
            Text(
              context.t('One place to sign in', '登录所需，尽在一处'),
              style: context.title,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              SessionScope.maybeOf(context)?.supportsPasskeys == true
                  ? context.t(
                      'Keep passwords, verification codes, passkeys and recovery codes together for each account.',
                      '按账号管理密码、验证码、通行密钥和恢复码。',
                    )
                  : context.t(
                      'Keep passwords, verification codes and recovery codes together for each account.',
                      '把密码、验证码和恢复码保存在同一个账号里。',
                    ),
              style: context
                  .type(16, color: context.muted)
                  .copyWith(height: 1.45),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              context.t('Add your first account', '添加第一个账号'),
              add,
              icon: CupertinoIcons.plus,
            ),
            const SizedBox(height: 6),
            CupertinoButton(
              onPressed: scan,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(CupertinoIcons.qrcode_viewfinder, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      context.t('Scan QR code', '扫描二维码'),
                      style: context.type(
                        16,
                        color: context.accent,
                        weight: .w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A pair of offset credential cards, drawn locally across all densities.
class const _Illustration() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 246,
        height: 160,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.translate(
              offset: const Offset(-22, -10),
              child: Transform.rotate(
                angle: -.21,
                child: Container(
                  width: 156,
                  height: 96,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: const LinearGradient(
                      colors: [Color(0xff32d5ba), Color(0xff087978)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(17, 12, 0, 0),
                  alignment: Alignment.topLeft,
                  child: const Icon(
                    CupertinoIcons.checkmark_shield,
                    color: CupertinoColors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(17, 8),
              child: Transform.rotate(
                angle: .12,
                child: Container(
                  width: 164,
                  height: 104,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: context.surface,
                    border: Border.all(color: context.line, width: .8),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x225343b4),
                        offset: Offset(0, 10),
                        blurRadius: 25,
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      Row(
                        children: [
                          const VaultMark(size: 34),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: .start,
                            children: [
                              Container(
                                height: 7,
                                width: 67,
                                color: context.line,
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: 6,
                                width: 45,
                                color: context.tint,
                              ),
                            ],
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          for (int i = 0; i < 8; i++)
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: context.accent.withValues(alpha: .85),
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 2,
              top: 10,
              child: Icon(
                CupertinoIcons.sparkles,
                size: 26,
                color: context.accent,
              ),
            ),
            Positioned(
              left: 6,
              bottom: 12,
              child: Icon(
                CupertinoIcons.sparkles,
                size: 20,
                color: context.green,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
