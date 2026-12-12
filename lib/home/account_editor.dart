import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../repository.dart';
import '../ui/design.dart';
import '../ui/disclosure.dart';
import 'generator.dart';
import 'recovery.dart';

class const AccountEditor({
  super.key,
  final AccountEntry? entry,
  final LoginIdentity? identity,
}) extends StatefulWidget {
  @override
  State<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState()
    extends State<AccountEditor>
    with TemporaryDisclosure {
  late final original =
      widget.entry?.value ??
      switch (widget.identity) {
        null => Account(issuer: ''),
        final identity => Account(
          issuer: identity.domain,
          name: identity.username,
          website: 'https://${identity.domain}',
        ),
      };
  late final service = TextEditingController(text: original.issuer);
  late final username = TextEditingController(text: original.name);
  late final website = TextEditingController(text: original.website);
  late final password = TextEditingController(text: original.password);
  late final notes = TextEditingController(text: original.notes);
  late List<String> recovery = original.recoveryCodes;

  Future<void> editCodes() async {
    final updated = await context.showPage<List<String>>(
      RecoveryEditor(
        recovery,
        label: [
          service.text.trim(),
          username.text.trim(),
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
    );
    if (mounted && updated != null) setState(() => recovery = updated);
  }

  @override
  void dispose() {
    for (final field in [service, username, website, password, notes]) {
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
        conceal();
      });
    }
  }

  Future<void> save() async {
    final issuer = service.text.trim();
    final name = widget.identity?.username ?? username.text.trim();
    if (issuer.isEmpty && name.isEmpty) {
      return context.alert(
        context.t('Enter a service or username.', '请输入服务或用户名。'),
      );
    }
    final site = website.text.trim();
    String url = '';
    if (site.isNotEmpty) {
      final uri = loginWebsite(site.contains('://') ? site : 'https://$site');
      if (uri == null) {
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
        if (widget.identity case final identity?) ...[
          Panel(
            padding: 0,
            child: OptionRow(
              CupertinoIcons.person_crop_circle_badge_checkmark,
              identity.domain,
              subtitle: identity.username,
            ),
          ),
          Message(
            context.t(
              'The same website and username link this login to your passkey. They are saved separately.',
              '网站和用户名相同的登录账号会关联此通行密钥，两者独立保存。',
            ),
          ),
        ] else
          Field(
            context.t('Username', '用户名'),
            username,
            hint: context.t('Email or login name', '邮箱或登录名'),
            maxLength: 1024,
          ),
        Field(
          context.t('Password', '密码'),
          password,
          obscure: !revealed,
          suffix: ActionIcon(
            revealed ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
            revealed
                ? context.t('Hide password', '隐藏密码')
                : context.t('Show password', '显示密码'),
            toggleDisclosure,
          ),
        ),
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: generate,
          child: Row(
            children: [
              const Icon(CupertinoIcons.wand_stars, size: 19),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  context.t('Generate password', '生成密码'),
                  style: context.type(16, color: context.accent, weight: .w500),
                ),
              ),
              Icon(
                CupertinoIcons.chevron_right,
                size: 15,
                color: context.muted,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (widget.identity == null)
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
        Panel(
          padding: 0,
          child: OptionRow(
            CupertinoIcons.doc_text,
            recovery.isEmpty
                ? context.t('Add recovery codes', '添加恢复码')
                : context.t(
                    'Edit ${recovery.length} recovery codes',
                    '编辑 ${recovery.length} 个恢复码',
                  ),
            action: editCodes,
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
