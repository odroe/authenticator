/// Only these fixed messages cross the boundary from untrusted setup data
/// into the UI. A URI parser's error can include an entire QR payload.
enum SetupIssue(final String message, final String chinese)
    implements FormatException {
  activation(
    'This QR activates Microsoft Authenticator. Choose “Set up a different authenticator app” in Security info, or ask your administrator to enable software OATH.',
    '这是 Microsoft Authenticator 的激活码。请在“安全信息”中选择设置其他身份验证器应用，或联系管理员确认是否允许软件 OATH。',
  ),
  link(
    'Use a valid otpauth TOTP or HOTP setup link.',
    '请输入有效的 otpauth TOTP 或 HOTP 设置链接。',
  ),
  repeated(
    'The setup link repeats a parameter. Request a new one.',
    '设置链接包含重复参数，请重新获取。',
  ),
  length('The setup data is too long.', '设置内容过长，请检查输入。'),
  label('Enter a service or username.', '请输入服务或用户名。'),
  base32('Check the Base32 setup key.', '请检查 Base32 设置密钥。'),
  steam('Check the Base64 Steam shared secret.', '请检查 Steam 的 Base64 共享密钥。'),
  steamOptions(
    'Steam Guard requires SHA1 and a 30-second period.',
    'Steam Guard 需要 SHA1 算法与 30 秒周期。',
  ),
  algorithm('Use SHA1, SHA256 or SHA512.', '请选择 SHA1、SHA256 或 SHA512。'),
  digits('Enter 6, 7 or 8 digits.', '验证码位数应为 6、7 或 8。'),
  period('Enter a positive whole number of seconds.', '请输入有效的正整数秒数。'),
  counter(
    'Enter the initial HOTP counter as a non-negative integer.',
    '请输入有效的 HOTP 初始计数，必须为非负整数。',
  ),
  unexpectedCounter('TOTP does not use a counter.', 'TOTP 不使用计数器，请检查设置链接。'),
  unexpectedPeriod('HOTP does not use a period.', 'HOTP 不使用刷新周期，请检查设置链接。'),
  batch(
    'Scan a QR code from the same Google transfer.',
    '请扫描同一次 Google 迁移中的二维码。',
  ),
  tooMany('Too many accounts. Export a smaller batch.', '账号数量过多，请分批迁移。'),
  migration(
    'Check the Google transfer QR code or export it again.',
    '请检查 Google 迁移二维码，或重新导出。',
  ),
  unsupported(
    'This transfer contains an unsupported account or format.',
    '此次迁移包含不支持的账号或格式。',
  );

  @override
  String? get source => null;
  @override
  int? get offset => null;
}
