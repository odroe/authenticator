import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../entities/parse_account.dart';
import '../entities/setup_issue.dart';
import '../import/google_migration.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/design.dart';
import 'account_editor.dart';
import 'google_import.screen.dart';
import 'manual_account.screen.dart';
import 'passkeys.dart';
import 'scan.screen.dart';
import 'widgets/code.dart';

/// A target is a snapshot of the selected login. Never merge a scanned token
/// into a different row just because the labels changed while scanning.
class const AddPage({
  super.key,
  final AccountEntry? target,
  final bool microsoft = false,
  final QrSource? initial,
}) extends StatefulWidget {
  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState() extends State<AddPage> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) start(widget.initial);
      });
    }
  }

  Future<void> login() async {
    final key = await context.showPage<String>(const AccountEditor());
    if (mounted && key != null) Navigator.pop(context, key);
  }

  Future<void> start([QrSource? source]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final Provisioning setup;
      if (source == null) {
        final result = await context.showPage<Account>(
          ManualAccountScreen(target: widget.target?.value),
        );
        if (!mounted || result == null) return;
        setup = Provisioning(result);
      } else {
        final text = await readQr(context, source);
        if (!mounted || text == null) return;
        if (text.startsWith('otpauth-migration:')) {
          if (widget.target != null || widget.microsoft) {
            return await context.alert(
              context.t('This is a Google transfer', '这是 Google 迁移码'),
              context.t(
                'Scan it from Add account to review the whole batch.',
                '请从“添加账号”扫描并核对整批账号。',
              ),
            );
          }
          final saved = await context.showPage<bool>(
            GoogleImportScreen(parseGoogleMigration(text)),
          );
          if (mounted && saved == true) Navigator.pop(context, '');
          return;
        }
        setup = parseProvisioning(text);
      }
      if (widget.microsoft &&
          (setup.account.otp!.type != .TOTP ||
              setup.account.otp!.format != .decimal)) {
        return await context.alert(
          context.t(
            'Microsoft setup requires a standard time-based code.',
            'Microsoft 设置需要标准的时间型验证码。',
          ),
        );
      }
      final key = await reviewSetup(context, setup, target: widget.target);
      if (mounted && key != null) Navigator.pop(context, key);
    } on SetupIssue catch (e) {
      if (mounted)
        await context.alert(
          context.t('Check the setup code', '请检查设置码'),
          context.t(e.message, e.chinese),
        );
    } catch (_) {
      if (mounted)
        await context.alert(
          context.t('Could not read the code', '无法读取验证码'),
          context.t(
            'Choose an image with one clear QR code, or enter the setup key manually.',
            '请选择包含一个清晰二维码的图片，或手动输入设置密钥。',
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final all = target == null && !widget.microsoft;
    return FormPage(
      all
          ? context.t('Add account', '添加账号')
          : widget.microsoft
          ? 'Microsoft'
          : context.t('Verification code', '验证码'),
      [
        if (all) ...[
          const SizedBox(height: 10),
          Panel(
            padding: 2,
            child: Column(
              children: [
                OptionRow(
                  CupertinoIcons.lock_fill,
                  context.t('New login', '新建登录账号'),
                  subtitle: context.t(
                    'Username, password and recovery codes',
                    '用户名、密码与恢复码',
                  ),
                  action: login,
                ),
                if (SessionScope.maybeOf(context)?.supportsPasskeys == true)
                  OptionRow(
                    CupertinoIcons.person_crop_circle_badge_checkmark,
                    context.t('Passkeys', '通行密钥'),
                    subtitle: context.t(
                      'Register on a website or restore a passkey',
                      '从网站注册或恢复已有通行密钥',
                    ),
                    action: () => context.showPage<void>(const PasskeysPage()),
                  ),
              ],
            ),
          ),
        ],
        if (target != null) ...[
          Heading(target.value.label),
          Message(
            context.t(
              'Only the verification code will change. Other saved details are kept.',
              '只更改验证码，保留已保存的其他信息。',
            ),
          ),
        ],
        if (widget.microsoft) const _MicrosoftSteps(),
        Heading(context.t('Verification code', '验证码')),
        Panel(
          padding: 2,
          child: Column(
            children: [
              OptionRow(
                CupertinoIcons.qrcode_viewfinder,
                context.t('Scan QR code', '扫描二维码'),
                subtitle: all
                    ? context.t(
                        'Including Google Authenticator transfers',
                        '也支持 Google 身份验证器迁移码',
                      )
                    : null,
                action: busy ? null : () => start(.camera),
              ),
              OptionRow(
                CupertinoIcons.photo,
                context.t('Choose QR image', '选择二维码图片'),
                action: busy ? null : () => start(.image),
              ),
              OptionRow(
                CupertinoIcons.keyboard,
                context.t('Enter manually', '手动输入'),
                subtitle: widget.microsoft ? null : 'TOTP, HOTP, Steam Guard',
                action: busy ? null : () => start(),
              ),
              OptionRow(
                CupertinoIcons.link,
                context.t('Paste setup link', '粘贴设置链接'),
                action: busy ? null : () => start(.link),
              ),
            ],
          ),
        ),
        if (all) ...[
          Heading(context.t('Moving accounts', '迁移账号')),
          Panel(
            padding: 2,
            child: OptionRow(
              CupertinoIcons.arrow_right_arrow_left,
              'Microsoft Authenticator',
              subtitle: context.t(
                'Set up a compatible account safely',
                '为兼容账号重新设置验证方式',
              ),
              action: () async {
                final key = await context.showPage<String>(
                  const AddPage(microsoft: true),
                );
                if (context.mounted && key != null) Navigator.pop(context, key);
              },
            ),
          ),
        ],
      ],
    );
  }
}

Future<String?> reviewSetup(
  BuildContext context,
  Provisioning setup, {
  AccountEntry? target,
}) async {
  final repo = AccountScope.read(context);
  final account = setup.account;
  if (target == null) {
    final String? key;
    try {
      key = repo.matchingKey(account);
    } on StateError {
      await context.alert(
        context.t('Multiple matching accounts', '有多个同名账号'),
        context.t(
          'Open the intended account and add its verification code there.',
          '请先打开目标账号，再添加验证码。',
        ),
      );
      return null;
    }
    if (key != null) target = AccountEntry(key, repo.get(key)!);
  }
  final accepted = await context.showPage<bool>(_Review(setup, target));
  if (!context.mounted || accepted != true) return null;
  if (target?.value.otp != null) {
    final replace = await context.confirm(
      title: context.t('Replace verification code?', '更换验证码？'),
      detail: context.t(
        'This replaces the existing key and any counter for ${target!.value.label}. Keep a working way to sign in.',
        '这会替换 ${target.value.label} 的原有密钥和计数器。请确认仍有可用的登录方式。',
      ),
      action: context.t('Replace', '替换'),
      destructive: true,
    );
    if (!context.mounted || !replace) return null;
  }
  try {
    if (target == null) return repo.add(account);
    repo.replace(target.key, target.value, target.value.withOtp(account.otp));
    return target.key;
  } catch (_) {
    await context.alert(
      context.t(
        'Could not save the code. Reopen the account and try again.',
        '无法保存验证码。请重新打开账号后再试。',
      ),
    );
    return null;
  }
}

class const _Review(final Provisioning setup, final AccountEntry? target)
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final value = setup.account;
    final otp = value.otp!;
    return FormPage(context.t('Review account', '核对账号'), [
      Heading(value.label),
      Panel(
        child: Column(
          crossAxisAlignment: .start,
          children: [
            CodeView(value),
            const SizedBox(height: 12),
            Text(
              [
                otp.kind,
                otp.algorithm.name.toUpperCase(),
                otp.format == .steam
                    ? context.t('5 Steam characters', '5 位 Steam 字符')
                    : context.t('${otp.digits} digits', '${otp.digits} 位'),
                if (otp.type == .TOTP)
                  context.t('${otp.period} seconds', '${otp.period} 秒'),
              ].join('  ·  '),
              style: context.caption,
            ),
          ],
        ),
      ),
      if (target != null)
        Message(
          context.t(
            'Save this code to ${target!.value.label}. Its other credentials will be kept.',
            '将此验证码保存到 ${target!.value.label}，保留其他凭据。',
          ),
          error: target!.value.labels != value.labels,
        ),
      if (setup.issuerMismatch)
        Message(
          context.t(
            'The QR label service (${setup.labelIssuer}) differs from its issuer (${value.issuer}). Verify the source.',
            '二维码标签中的服务（${setup.labelIssuer}）与签发者（${value.issuer}）不一致。请核实来源。',
          ),
          error: true,
        ),
      if (otp.type == .HOTP) ...[
        if (otp.algorithm.name != 'sha1')
          Message(
            context.t(
              'SHA-256 and SHA-512 HOTP are extensions. Check service compatibility.',
              'SHA-256 与 SHA-512 HOTP 为扩展算法，请先确认服务兼容。',
            ),
            error: true,
          ),
        Message(
          context.t(
            'HOTP keeps this entire login on one device. Any synced copy will be removed.',
            'HOTP 要求整条账号仅在此设备保存。已同步的副本将被移除。',
          ),
          error: true,
        ),
      ],
      Message(
        context.t(
          'Saving here does not finish enrollment. Verify the code at the service before removing an existing sign-in method.',
          '本地保存后，还需回到服务端验证。验证成功前请保留原有登录方式。',
        ),
      ),
      PrimaryButton(
        target == null
            ? context.t('Add', '添加')
            : context.t('Save to account', '保存到账号'),
        () => Navigator.pop(context, true),
      ),
    ]);
  }
}

class const _MicrosoftSteps() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Heading(context.t('One account at a time', '逐个账号设置')),
      Message(
        context.t(
          'Keep another sign-in or recovery method ready. Some services replace the old key as soon as you start setup.',
          '请先确认其他登录或恢复方式可用。有些服务会在开始设置时撤销旧密钥。',
        ),
      ),
      Panel(
        padding: 0,
        child: Column(
          children: [
            OptionRow(
              CupertinoIcons.person,
              context.t('Personal Microsoft account', 'Microsoft 个人账号'),
              subtitle: context.t(
                'In account security, add an authenticator and choose to use a different authenticator app.',
                '进入账号安全设置，添加身份验证器并选择使用其他身份验证器应用。',
              ),
            ),
            OptionRow(
              CupertinoIcons.building_2_fill,
              context.t('Work or school', '工作或学校账号'),
              subtitle: context.t(
                'In Security info, add a sign-in method and choose a different authenticator app. If unavailable, ask your administrator about software OATH.',
                '在“安全信息”中添加登录方法，再选择其他身份验证器应用。若无此选项，请联系管理员确认是否支持软件 OATH。',
              ),
            ),
            OptionRow(
              CupertinoIcons.globe,
              context.t('Other services', '其他服务'),
              subtitle: context.t(
                'Request a new authenticator code in each service’s security settings.',
                '到每个服务的安全设置中请求新的身份验证器设置码。',
              ),
            ),
          ],
        ),
      ),
      Message(
        context.t(
          'Scan the new TOTP QR or enter its key below. Check the preview, save, then verify with the service before deciding whether to remove the old method. Microsoft cloud backups, push approvals, passwordless sign-in and device activation codes cannot be transferred here.',
          '扫描新的 TOTP 二维码或输入密钥，核对并保存后回到服务验证。成功后再决定是否移除旧方式。此处不支持迁移微软云备份、推送批准、无密码登录或设备激活码。',
        ),
      ),
    ],
  );
}
