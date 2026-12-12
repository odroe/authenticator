import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/passwords.dart';
import '../ui/copy.dart';
import '../ui/design.dart';

class const GeneratorPage({super.key, final bool select = false})
    extends StatefulWidget {
  @override
  State<GeneratorPage> createState() => _GeneratorPageState();
}

class _GeneratorPageState() extends State<GeneratorPage> {
  int length = 22;
  bool avoid = true;
  final groups = Alphabet.values.toSet();
  late String password = generatePassword(length, groups);

  void refresh() => setState(
    () => password = generatePassword(length, groups, avoidAmbiguous: avoid),
  );

  @override
  Widget build(
    BuildContext context,
  ) => FormPage(context.t('Password generator', '密码生成器'), [
    const SizedBox(height: 14),
    Panel(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                for (final character in password.split(''))
                  TextSpan(
                    text: character,
                    style: TextStyle(
                      color: Alphabet.digits.characters.contains(character)
                          ? context.accent
                          : Alphabet.symbols.characters.contains(character)
                          ? context.green
                          : context.ink,
                    ),
                  ),
              ],
            ),
            style: context
                .type(25, weight: .w600, spacing: 1.2)
                .copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.t('Generated on this device', '在本机生成'),
                  style: context.caption,
                ),
              ),
              ActionIcon(
                CupertinoIcons.arrow_clockwise,
                context.t('Regenerate', '重新生成'),
                refresh,
              ),
              CopyButton(password, context.t('Copy password', '复制密码')),
            ],
          ),
        ],
      ),
    ),
    Heading(
      context.t('Length', '长度'),
      trailing: Text('$length', style: context.type(18, weight: .w600)),
    ),
    CupertinoSlider(
      value: length.toDouble(),
      min: 12,
      max: 64,
      divisions: 52,
      onChanged: (value) {
        if (value.round() == length) return;
        length = value.round();
        refresh();
      },
    ),
    Heading(context.t('Characters', '字符')),
    Panel(
      padding: 6,
      child: Column(
        children: [
          for (final group in Alphabet.values)
            _SwitchLine(
              switch (group) {
                .upper => context.t('Uppercase  A–Z', '大写字母  A–Z'),
                .lower => context.t('Lowercase  a–z', '小写字母  a–z'),
                .digits => context.t('Numbers  0–9', '数字  0–9'),
                .symbols => context.t('Symbols  !@#', '符号  !@#'),
              },
              groups.contains(group),
              groups.length == 1 && groups.contains(group)
                  ? null
                  : (enabled) {
                      enabled ? groups.add(group) : groups.remove(group);
                      refresh();
                    },
            ),
          _SwitchLine(
            context.t('Avoid similar characters', '排除易混淆的字符'),
            avoid,
            (value) {
              avoid = value;
              refresh();
            },
          ),
        ],
      ),
    ),
    if (widget.select) ...[
      const SizedBox(height: 22),
      PrimaryButton(
        context.t('Use password', '使用此密码'),
        () => Navigator.of(context).pop(password),
      ),
    ],
    Message(
      context.t(
        'A new password only takes effect after you change it on the website.',
        '你还需要在对应网站修改密码，新密码才会生效。',
      ),
    ),
  ]);
}

class const _SwitchLine(
  final String label,
  final bool value,
  final ValueChanged<bool>? change,
) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: context.type(16))),
          CupertinoSwitch(
            value: value,
            activeTrackColor: context.accent,
            onChanged: change,
          ),
        ],
      ),
    ),
  );
}
