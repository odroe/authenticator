import 'package:cupertino_ui/cupertino_ui.dart';

extension VaultDesign on BuildContext {
  bool get chinese => Localizations.localeOf(this).languageCode == 'zh';
  String t(String english, String chineseText) =>
      chinese ? chineseText : english;
  bool get dark => CupertinoTheme.brightnessOf(this) == Brightness.dark;
  Color get paper => dark ? const Color(0xff11121b) : const Color(0xfff6f7fb);
  Color get surface => dark ? const Color(0xff1d1f2b) : const Color(0xffffffff);
  Color get muted => dark ? const Color(0xffa6abbf) : const Color(0xff636a80);
  Color get ink => dark ? const Color(0xfff3f4ff) : const Color(0xff1b1e35);
  Color get line => dark ? const Color(0xff343746) : const Color(0xffe4e6ee);
  Color get accent => dark ? const Color(0xffafaaff) : const Color(0xff5244d9);
  Color get tint => dark ? const Color(0xff312e53) : const Color(0xffebeaff);
  Color get green => dark ? const Color(0xff60e4c4) : const Color(0xff007c64);
  Color get danger => dark ? const Color(0xffff8d86) : const Color(0xffbd3533);
  bool get large => MediaQuery.textScalerOf(this).scale(16) > 22;
  TextStyle type(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? spacing,
  }) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    letterSpacing: spacing,
    height: 1.25,
  );
  TextStyle get caption => type(14, color: muted);
  TextStyle get title => type(26, weight: .w700, spacing: -.75);

  Future<T?> showPage<T>(Widget page) =>
      Navigator.of(this).push<T>(CupertinoPageRoute<T>(builder: (_) => page));

  Future<void> saveFailed() => alert(
    t('Could not save changes', '无法保存更改'),
    t(
      'The account may have changed. Reopen it and try again.',
      '账号可能已经发生变化，请重新打开后再试。',
    ),
  );

  Future<bool> confirm({
    required String title,
    required String detail,
    required String action,
    bool destructive = false,
  }) async =>
      await showCupertinoDialog<bool>(
        context: this,
        builder: (context) => CupertinoAlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t('Cancel', '取消')),
            ),
            CupertinoDialogAction(
              isDestructiveAction: destructive,
              isDefaultAction: !destructive,
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> alert(String title, [String? message]) => showCupertinoDialog(
    context: this,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(t('OK', '好')),
        ),
      ],
    ),
  );
}

/// The action label is already exposed by its button. The visual hint adds
/// hover and long press support without duplicating screen-reader text.
class const ActionHint(
  final String label, {
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RawTooltip(
    semanticsTooltip: null,
    hoverDelay: const Duration(milliseconds: 450),
    tooltipBuilder: (context, animation) => FadeTransition(
      opacity: animation,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 270),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.ink,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          maxLines: 3,
          overflow: .ellipsis,
          style: context.type(13, color: context.surface, weight: .w500),
        ),
      ),
    ),
    child: Semantics(container: true, child: child),
  );
}

class const ActionIcon(
  final IconData icon,
  final String label,
  final VoidCallback? action, {
  super.key,
  final Color? color,
  final double size = 20,
  final bool primary = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ActionHint(
    label,
    child: CupertinoButton(
      minimumSize: const Size.square(44),
      padding: EdgeInsets.zero,
      onPressed: action,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: primary ? const Color(0xff5548df) : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SizedBox.square(
          dimension: primary ? 40 : 36,
          child: Icon(
            icon,
            semanticLabel: label,
            size: size,
            color: action == null
                ? context.muted.withValues(alpha: .5)
                : primary
                ? CupertinoColors.white
                : color ?? context.muted,
          ),
        ),
      ),
    ),
  );
}

class const PrimaryButton(
  final String label,
  final VoidCallback? action, {
  super.key,
  final IconData? icon,
  final bool busy = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: CupertinoButton(
      onPressed: busy ? null : action,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      color: const Color(0xff5346db),
      disabledColor: context.line,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        mainAxisSize: .min,
        mainAxisAlignment: .center,
        children: [
          if (busy)
            const CupertinoActivityIndicator()
          else if (icon != null)
            Icon(icon, size: 19, color: CupertinoColors.white),
          if (busy || icon != null) const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              textAlign: .center,
              style: context.type(
                16,
                weight: .w600,
                color: busy || action == null
                    ? context.muted
                    : CupertinoColors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class const Panel({
  required final Widget child,
  super.key,
  final double padding = 16,
  final Color? color,
  final double radius = 18,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color ?? context.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: color == null ? context.line : const Color(0x00000000),
        width: .7,
      ),
    ),
    padding: EdgeInsets.all(padding),
    child: child,
  );
}

class const Heading(final String text, {super.key, final Widget? trailing})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 9, left: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: context.type(15, color: context.muted, weight: .w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class const OptionRow(
  final IconData icon,
  final String title, {
  super.key,
  final String? subtitle,
  final VoidCallback? action,
  final Widget? trailing,
  final Color? color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final shade = color ?? context.accent;
    final row = Row(
      children: [
        Container(
          decoration: BoxDecoration(
            color: shade.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(10),
          ),
          width: 36,
          height: 36,
          child: Icon(icon, size: 20, color: shade),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Text(
                title,
                style: context.type(16, weight: .w600, color: color),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: context.caption),
              ],
            ],
          ),
        ),
        if (trailing != null || action != null) const SizedBox(width: 8),
        if (trailing != null)
          trailing!
        else if (action != null)
          Icon(CupertinoIcons.chevron_right, size: 14, color: context.muted),
      ],
    );
    const padding = EdgeInsets.symmetric(vertical: 13, horizontal: 14);
    return action == null
        ? Padding(padding: padding, child: row)
        : CupertinoButton(onPressed: action, padding: padding, child: row);
  }
}

class const DetailPane(final List<Widget> children, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 610),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 96),
        children: children,
      ),
    ),
  );
}

class const FormPage(
  final String title,
  final List<Widget> children, {
  super.key,
  final Widget? trailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: context.paper,
    navigationBar: CupertinoNavigationBar(
      middle: Text(title),
      trailing: trailing,
      backgroundColor: context.paper,
      previousPageTitle: context.t('Back', '返回'),
    ),
    child: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 610),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
            children: children,
          ),
        ),
      ),
    ),
  );
}

class const Field(
  final String label,
  final TextEditingController controller, {
  super.key,
  final String? hint,
  final bool obscure = false,
  final Widget? suffix,
  final TextInputType? keyboardType,
  final int lines = 1,
  final int? maxLength,
  final bool autofocus = false,
  final ValueChanged<String>? onChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: .start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 6),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: context.type(14, weight: .w500, color: context.muted),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.surface,
            border: Border.all(color: context.line),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  label: label,
                  child: CupertinoTextField(
                    controller: controller,
                    placeholder: hint,
                    placeholderStyle: context.type(16, color: context.muted),
                    obscureText: obscure,
                    autofocus: autofocus,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    enableSuggestions: false,
                    smartDashesType: .disabled,
                    smartQuotesType: .disabled,
                    minLines: lines,
                    maxLines: lines == 1 ? 1 : null,
                    maxLength: maxLength,
                    keyboardType:
                        keyboardType ??
                        (lines == 1
                            ? TextInputType.text
                            : TextInputType.multiline),
                    textInputAction: lines == 1 ? .next : .newline,
                    onChanged: onChanged,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    style: context.type(16),
                    decoration: null,
                  ),
                ),
              ),
              ?suffix,
            ],
          ),
        ),
      ],
    ),
  );
}

class const Message(final String message, {super.key, final bool error = false})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Semantics(
      liveRegion: error,
      child: Text(
        message,
        style: context.type(14, color: error ? context.danger : context.muted),
      ),
    ),
  );
}
