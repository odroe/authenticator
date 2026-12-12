import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../platform/device.dart';
import '../session.dart';
import 'design.dart';

/// A successful write never puts the copied secret in the confirmation.
class const CopyButton(
  final String value,
  final String label, {
  super.key,
  final Widget? child,
  final Color? color,
  final String? semanticLabel,
}) extends StatefulWidget {
  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState() extends State<CopyButton> {
  Timer? _feedback;
  int _revision = 0;

  @override
  void didUpdateWidget(CopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _revision++;
      _feedback?.cancel();
      _feedback = null;
    }
  }

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  Future<void> copy() async {
    final revision = _revision;
    final session = SessionScope.maybeOf(context);
    if (session != null && (session.status != .ready || session.covered))
      return;
    try {
      await vaultPlatform.invokeMethod<void>('copy', widget.value);
    } on PlatformException {
      if (mounted && revision == _revision) {
        await context.alert(
          context.t('Could not copy', '复制失败'),
          context.t(
            'Unable to write to the clipboard. Please try again.',
            '无法写入剪贴板，请重试。',
          ),
        );
      }
      return;
    }
    if (!mounted || revision != _revision) return;
    _feedback?.cancel();
    setState(() {
      _feedback = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _feedback = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final done = _feedback != null;
    final icon = Icon(
      done ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.doc_on_doc,
      color: done ? context.green : widget.color ?? context.accent,
      size: 19,
    );
    return ActionHint(
      done ? context.t('Copied', '已复制') : widget.label,
      child: Semantics(
        label: done
            ? context.t('Copied', '已复制')
            : widget.semanticLabel ?? widget.label,
        button: true,
        liveRegion: done,
        excludeSemantics: true,
        onTap: copy,
        child: CupertinoButton(
          onPressed: copy,
          minimumSize: const Size.square(44),
          padding: EdgeInsets.zero,
          child: widget.child == null
              ? icon
              : Row(
                  mainAxisSize: .min,
                  children: [
                    Flexible(child: widget.child!),
                    const SizedBox(width: 10),
                    icon,
                  ],
                ),
        ),
      ),
    );
  }
}
