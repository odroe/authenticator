import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../entities/parse_account.dart';
import '../entities/setup_issue.dart';
import '../ui/design.dart';

enum _ManualMode() {
  totp,
  hotp,
  steam,
}

class const ManualAccountScreen({super.key, final Account? target})
    extends StatefulWidget {
  @override
  State<ManualAccountScreen> createState() => _ManualAccountScreenState();
}

class _ManualAccountScreenState() extends State<ManualAccountScreen> {
  late final issuer = TextEditingController(text: widget.target?.issuer);
  late final name = TextEditingController(text: widget.target?.name);
  final secret = TextEditingController();
  final steam = TextEditingController();
  final digits = TextEditingController(text: '6');
  final period = TextEditingController(text: '30');
  final counter = TextEditingController();
  _ManualMode mode = .totp;
  String algorithm = 'SHA1';
  bool advanced = false;
  String? error;

  @override
  void dispose() {
    for (final field in [
      issuer,
      name,
      secret,
      steam,
      digits,
      period,
      counter,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void submit() {
    try {
      final account = accountFromFields(
        type: mode == .hotp ? .HOTP : .TOTP,
        issuer: issuer.text.trim(),
        name: name.text.trim(),
        secret: mode == .steam
            ? steamSecretFromBase64(steam.text.trim())
            : secret.text.replaceAll(RegExp(r'\s+'), ''),
        algorithm: mode == .steam ? 'SHA1' : algorithm,
        digits: digits.text,
        period: mode == .steam ? '30' : period.text,
        counter: mode == .hotp ? counter.text : null,
        format: mode == .steam ? .steam : .decimal,
      );
      Navigator.pop(context, account);
    } on SetupIssue catch (e) {
      setState(() => error = context.t(e.message, e.chinese));
    }
  }

  Widget choices<T extends Object>(
    List<T> values,
    T current,
    String Function(T) label,
    ValueChanged<T> select,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        Semantics(
          selected: value == current,
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            color: value == current ? context.tint : context.surface,
            onPressed: () => setState(() {
              select(value);
              error = null;
            }),
            child: Text(
              label(value),
              style: context.type(
                16,
                weight: .w600,
                color: value == current ? context.accent : context.muted,
              ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(
    BuildContext context,
  ) => FormPage(context.t('Manual entry', '手动输入'), [
    const SizedBox(height: 10),
    choices(
      _ManualMode.values,
      mode,
      (v) => v == .steam ? 'Steam' : v.name.toUpperCase(),
      (v) => mode = v,
    ),
    Message(switch (mode) {
      .totp => context.t(
        'Time-based codes refresh automatically.',
        '动态验证码会随时间自动刷新。',
      ),
      .hotp => context.t(
        'Counter-based codes advance manually. The login stays on this device.',
        '计数验证码需手动递增，账号仅保存在此设备。',
      ),
      .steam => context.t(
        'Requires an existing Steam Guard shared secret. This does not enroll a device or approve confirmations.',
        '需要已有的 Steam Guard 共享密钥，不支持设备注册或批准确认。',
      ),
    }),
    if (widget.target == null) ...[
      Field(context.t('Service / issuer', '服务名称'), issuer, maxLength: 1024),
      Field(context.t('Account (optional)', '账号（选填）'), name, maxLength: 1024),
    ] else
      Heading(widget.target!.label),
    Field(
      mode == .steam
          ? context.t('Steam shared secret (Base64)', 'Steam 共享密钥（Base64）')
          : context.t('Base32 secret', 'Base32 密钥'),
      mode == .steam ? steam : secret,
      obscure: true,
    ),
    if (mode == .hotp)
      Field(
        context.t('Initial counter', '初始计数'),
        counter,
        keyboardType: TextInputType.number,
      ),
    if (mode != .steam) ...[
      Panel(
        padding: 0,
        child: OptionRow(
          CupertinoIcons.slider_horizontal_3,
          context.t('Code settings', '验证码设置'),
          subtitle: [
            algorithm,
            context.t('${digits.text} digits', '${digits.text} 位'),
            if (mode == .totp) '${period.text}s',
          ].join('  ·  '),
          action: () => setState(() => advanced = !advanced),
          trailing: Icon(
            advanced ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
            size: 16,
            color: context.muted,
          ),
        ),
      ),
      if (advanced) ...[
        Heading(context.t('Algorithm', '算法')),
        choices(
          ['SHA1', 'SHA256', 'SHA512'],
          algorithm,
          (v) => v.replaceFirst('SHA', 'SHA-'),
          (v) => algorithm = v,
        ),
        const SizedBox(height: 18),
        Field(
          context.t('Digits (6–8)', '位数（6–8）'),
          digits,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
        ),
        if (mode == .totp)
          Field(
            context.t('Period in seconds', '刷新周期（秒）'),
            period,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
      ],
    ],
    if (error != null) Message(error!, error: true),
    const SizedBox(height: 18),
    PrimaryButton(context.t('Review', '核对信息'), submit),
  ]);
}
