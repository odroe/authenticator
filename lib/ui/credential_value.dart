import 'package:cupertino_ui/cupertino_ui.dart';

import 'copy.dart';
import 'design.dart';
import 'disclosure.dart';

/// Disclosure is independent of copying and expires after 20 seconds.
class const CredentialValue(
  final String label,
  final String value, {
  final bool secret = false,
  final Widget? action,
}) extends StatefulWidget {
  @override
  State<CredentialValue> createState() => _CredentialValueState();
}

class _CredentialValueState()
    extends State<CredentialValue>
    with TemporaryDisclosure {
  @override
  void didUpdateWidget(CredentialValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) conceal();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = widget.secret && !revealed;
    final contents = Column(
      crossAxisAlignment: .start,
      children: [
        Text(widget.label, style: context.caption),
        const SizedBox(height: 3),
        Text(
          hidden ? '••••••••••' : widget.value,
          style: context.type(16, weight: .w500),
          semanticsLabel: hidden ? context.t('Hidden', '已隐藏') : null,
        ),
      ],
    );
    final controls = Row(
      mainAxisSize: .min,
      children: [
        ?widget.action,
        if (widget.secret)
          ActionIcon(
            hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
            hidden
                ? context.t(
                    'Show ${widget.label.toLowerCase()}',
                    '显示${widget.label}',
                  )
                : context.t(
                    'Hide ${widget.label.toLowerCase()}',
                    '隐藏${widget.label}',
                  ),
            toggleDisclosure,
          ),
        CopyButton(
          widget.value,
          context.t('Copy ${widget.label.toLowerCase()}', '复制${widget.label}'),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
      child: context.large
          ? Column(crossAxisAlignment: .start, children: [contents, controls])
          : Row(
              children: [
                Expanded(child: contents),
                controls,
              ],
            ),
    );
  }
}
