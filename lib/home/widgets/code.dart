import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../entities/account.dart';
import '../../entities/account_code.dart';
import '../../repository.dart';
import '../../ui/copy.dart';
import '../../ui/design.dart';

/// All mounted codes share a single second-aligned wakeup. No ticking when
/// only passwords or HOTP accounts are visible or when the app leaves focus.
class _Clock() extends ChangeNotifier with WidgetsBindingObserver {
  Timer? _tick;
  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      WidgetsBinding.instance.addObserver(this);
      _schedule();
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _tick?.cancel();
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  void _schedule() {
    _tick?.cancel();
    _tick = Timer(
      Duration(
        milliseconds: 1000 - DateTime.now().millisecondsSinceEpoch % 1000,
      ),
      () {
        notifyListeners();
        if (hasListeners) _schedule();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _tick?.cancel();
    if (state == .resumed) {
      notifyListeners();
      _schedule();
    }
  }
}

final _clock = _Clock();

String formatCode(String code) {
  if (code.length == 5) return code;
  final split = code.length ~/ 2;
  return '${code.substring(0, split)} ${code.substring(split)}';
}

class const CodeView(
  final Account account, {
  super.key,
  final String? accountKey,
  final bool compact = false,
  final DateTime Function()? clock,
}) extends StatefulWidget {
  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState() extends State<CodeView> {
  String? code;
  int? interval;
  int remaining = 0;
  Otp get otp => widget.account.otp!;

  void update() {
    final now = widget.clock?.call() ?? DateTime.now();
    final second = now.millisecondsSinceEpoch ~/ 1000;
    if (otp.type == .TOTP && otp.period > 0) {
      remaining = otp.period - second % otp.period;
      final current = second ~/ otp.period;
      if (interval == current) return;
      interval = current;
    }
    try {
      code = accountCode(widget.account, at: now);
    } on FormatException {
      code = null;
    } on RangeError {
      code = null;
    }
  }

  void tick() => setState(update);

  void start() {
    interval = null;
    update();
    if (otp.type == .TOTP && code != null) _clock.addListener(tick);
  }

  @override
  void initState() {
    super.initState();
    start();
  }

  @override
  void didUpdateWidget(CodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account.otp == otp && oldWidget.clock == widget.clock) return;
    _clock.removeListener(tick);
    start();
  }

  @override
  void dispose() {
    _clock.removeListener(tick);
    super.dispose();
  }

  Future<void> advance() async {
    final expected = widget.account;
    final key = widget.accountKey!;
    final confirmed = await context.confirm(
      title: context.t('Advance counter?', '递增计数器？'),
      detail: context.t(
        'This replaces the current code for ${expected.label}. Skipping a code may require resynchronization with the service.',
        '这会替换 ${expected.label} 的当前验证码。跳过验证码可能需要与服务重新同步。',
      ),
      action: context.t('Next code', '下一个验证码'),
    );
    if (!mounted || !confirmed) return;
    try {
      AccountScope.read(context).advanceHotp(key, expected);
    } catch (_) {
      await context.alert(
        context.t(
          'Could not advance the counter. Reopen the account.',
          '无法递增计数器，请重新打开账号。',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = code;
    if (value == null) {
      return Text(
        context.t('Unable to generate code', '无法生成验证码'),
        style: context.type(14, color: context.danger),
      );
    }
    final text = formatCode(value);
    final expiry = otp.type == .TOTP && remaining <= 5;
    final colour = expiry ? context.danger : context.accent;
    final copy = CopyButton(
      value,
      context.t('Copy code', '复制验证码'),
      color: colour,
      semanticLabel: context.t(
        '${widget.account.label}. Code ${value.split('').join(' ')}. Copy',
        '${widget.account.label}，验证码 ${value.split('').join(' ')}，复制',
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          maxLines: 1,
          style: context
              .type(
                widget.compact ? 22 : 36,
                weight: .w600,
                spacing: widget.compact ? .6 : 1.3,
                color: colour,
              )
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
    if (otp.type == .HOTP) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          copy,
          Wrap(
            crossAxisAlignment: .center,
            spacing: 12,
            children: [
              Text(
                context.t('Counter ${otp.counter}', '计数 ${otp.counter}'),
                style: context.caption,
              ),
              if (widget.accountKey != null && !widget.compact)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: advance,
                  child: Text(context.t('Next code', '下一个验证码')),
                ),
            ],
          ),
        ],
      );
    }
    if (context.large) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          copy,
          Text(
            context.t('$remaining seconds left', '剩余 $remaining 秒'),
            style: context.caption,
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: copy),
        ),
        const SizedBox(width: 8),
        Semantics(
          container: true,
          label: context.t('$remaining seconds left', '剩余 $remaining 秒'),
          excludeSemantics: true,
          child: CustomPaint(
            painter: _Dial(
              remaining / otp.period,
              colour,
              colour.withValues(alpha: .15),
            ),
            child: SizedBox.square(
              dimension: widget.compact ? 31 : 44,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$remaining',
                    style: context
                        .type(
                          widget.compact ? 12 : 15,
                          color: colour,
                          weight: .w600,
                        )
                        .copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class const _Dial(final double fraction, final Color color, final Color track)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    final rect = (Offset.zero & size).deflate(2);
    canvas.drawOval(rect, paint..color = track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_Dial other) =>
      fraction != other.fraction ||
      color != other.color ||
      track != other.track;
}
