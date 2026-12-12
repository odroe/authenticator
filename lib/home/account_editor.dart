import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../repository.dart';
import '../ui/design.dart';
import 'generator.dart';

class const AccountEditor({
  super.key,
  final AccountEntry? entry,
  final bool addCodes = false,
}) extends StatefulWidget {
  @override
  State<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState() extends State<AccountEditor> {
  late final original = widget.entry?.value ?? Account(issuer: '');
  late final service = TextEditingController(text: original.issuer);
  late final username = TextEditingController(text: original.name);
  late final website = TextEditingController(text: original.website);
  late final password = TextEditingController(text: original.password);
  late final notes = TextEditingController(text: original.notes);
  late final codes = TextEditingController(
    text: original.recoveryCodes.join('\n'),
  );
  bool revealPassword = false;
  late bool editCodes = widget.addCodes;

  @override
  void dispose() {
    for (final field in [service, username, website, password, notes, codes]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> generate() async {
    final value = await context.showPage<String>(
      const GeneratorPage(select: true),
    );
    if (mounted && value != null) {
      setState(() {
        password.text = value;
        revealPassword = false;
      });
    }
  }

  Future<void> save() async {
    final issuer = service.text.trim();
    final name = username.text.trim();
    if (issuer.isEmpty && name.isEmpty) {
      return context.alert(
        context.t('Enter a service or username.', '请输入服务或用户名。'),
      );
    }
    final site = website.text.trim();
    String url = '';
    if (site.isNotEmpty) {
      final uri = Uri.tryParse(site.contains('://') ? site : 'https://$site');
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          site.contains(RegExp(r'[\s\\]')) ||
          uri.hasQuery ||
          uri.hasFragment) {
        return context.alert(
          context.t('Check the website', '请检查网站地址'),
          context.t(
            'Enter a domain or HTTPS address without credentials, query or fragment.',
            '输入域名或 HTTPS 网址，去掉凭据、查询参数和片段。',
          ),
        );
      }
      url = uri.toString();
    }
    final recovery = editCodes
        ? codes.text
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList()
        : original.recoveryCodes;
    if (recovery.toSet().length != recovery.length) {
      return context.alert(
        context.t('Remove duplicate recovery codes.', '请移除重复的恢复码。'),
      );
    }
    if (password.text.isEmpty &&
        original.otp == null &&
        recovery.isEmpty &&
        name.isEmpty) {
      return context.alert(
        context.t(
          'Add a username, password or recovery code.',
          '请添加用户名、密码或恢复码。',
        ),
      );
    }
    final account = original.copyWith(
      issuer: issuer,
      name: name,
      website: url,
      password: password.text,
      notes: notes.text,
      recoveryCodes: recovery,
    );
    final entry = widget.entry;
    if (entry != null &&
        (original.password.isNotEmpty && account.password.isEmpty ||
            !recovery.toSet().containsAll(original.recoveryCodes))) {
      if (!await context.confirm(
            title: context.t('Remove saved credentials?', '移除已存凭据？'),
            detail: context.t(
              'You removed a password or recovery codes for ${original.label}. Make sure you can still sign in.',
              '你移除了 ${original.label} 的密码或恢复码。请确认仍有其他方式登录。',
            ),
            action: context.t('Save changes', '保存更改'),
            destructive: true,
          ) ||
          !mounted)
        return;
    }
    final repository = AccountScope.read(context);
    if (entry == null &&
        repository.values.any((item) => item.labels == account.labels)) {
      return context.alert(
        context.t('This account already exists', '已有此账号'),
        context.t(
          'Edit the existing entry or choose a different service or username.',
          '请编辑已有的账号，或使用不同的服务名称或用户名。',
        ),
      );
    }
    try {
      final String key;
      if (entry == null) {
        key = repository.add(account);
      } else {
        key = entry.key;
        repository.replace(key, original, account);
      }
      Navigator.pop(context, key);
    } catch (_) {
      await context.alert(
        context.t('Could not save', '无法保存'),
        context.t(
          'The account may have changed. Check it before trying again.',
          '账号可能已发生变化，请核对后重试。',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.entry == null;
    return FormPage(
      isNew
          ? context.t('New login', '新建登录账号')
          : context.t('Edit account', '编辑账号'),
      [
        const SizedBox(height: 10),
        Field(
          context.t('Service', '服务名称'),
          service,
          hint: context.t('App or website', '应用或网站名称'),
          maxLength: 1024,
        ),
        Field(
          context.t('Username', '用户名'),
          username,
          hint: context.t('Email or login name', '邮箱或登录名'),
          maxLength: 1024,
        ),
        Field(
          context.t('Password', '密码'),
          password,
          obscure: !revealPassword,
          suffix: ActionIcon(
            revealPassword ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
            revealPassword
                ? context.t('Hide password', '隐藏密码')
                : context.t('Show password', '显示密码'),
            () => setState(() => revealPassword = !revealPassword),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: generate,
            child: Row(
              mainAxisSize: .min,
              children: [
                const Icon(CupertinoIcons.wand_stars, size: 19),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    context.t('Generate password', '生成密码'),
                    style: context.type(
                      16,
                      color: context.accent,
                      weight: .w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Field(
          context.t('Website', '网站'),
          website,
          hint: 'example.com',
          keyboardType: TextInputType.url,
        ),
        if (original.otp != null) ...[
          Panel(
            padding: 0,
            child: OptionRow(
              CupertinoIcons.number,
              original.otp!.kind,
              subtitle: context.t(
                'Editing this login keeps the verification key and settings intact.',
                '编辑账号将保留原有验证密钥和设置。',
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (editCodes)
          Field(
            context.t('Recovery codes', '恢复码'),
            codes,
            lines: 4,
            hint: context.t('One unused code per line', '每行一个未使用的恢复码'),
          )
        else
          Panel(
            padding: 0,
            child: OptionRow(
              CupertinoIcons.doc_text,
              original.recoveryCodes.isEmpty
                  ? context.t('Add recovery codes', '添加恢复码')
                  : context.t(
                      'Edit ${original.recoveryCodes.length} recovery codes',
                      '编辑 ${original.recoveryCodes.length} 个恢复码',
                    ),
              action: () => setState(() => editCodes = true),
            ),
          ),
        const SizedBox(height: 14),
        Field(context.t('Notes', '备注'), notes, lines: 3),
        const SizedBox(height: 8),
        PrimaryButton(context.t('Save', '保存'), save),
      ],
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: save,
        child: Text(context.t('Save', '保存')),
      ),
    );
  }
}
