import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../repository.dart';
import '../../ui/design.dart';

class const UndoNotice({super.key}) extends StatefulWidget {
  @override
  State<UndoNotice> createState() => _UndoNoticeState();
}

class _UndoNoticeState() extends State<UndoNotice> {
  Timer? timer;
  DateTime? deadline;
  bool restored = false;
  bool finished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AccountScope.of(context).undoDeadline;
    if (next == deadline) return;
    timer?.cancel();
    deadline = next;
    finished = next == null;
    if (finished) {
      timer = Timer(
        const Duration(seconds: 2),
        () => setState(() => finished = false),
      );
    } else {
      restored = false;
      timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final label = repo.undoLabel;
    if (label == null && !finished) return const SizedBox.shrink();
    final ink = context.surface;
    final message = label != null
        ? context.t('Deleted $label', '已删除 $label')
        : restored
        ? context.t('Account restored', '账号已恢复')
        : context.t('Undo expired', '撤销时间已过');
    final text = Text(
      message,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: context.type(15, color: ink, weight: .w500),
    );
    final action = label == null
        ? null
        : CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onPressed: () {
              try {
                repo.undo();
                restored = true;
              } catch (_) {
                context.alert(context.t('Unable to undo deletion', '无法撤销删除'));
              }
            },
            child: Text(
              context.t('Undo', '撤销'),
              style: context.type(16, color: ink, weight: .w700),
            ),
          );
    return Padding(
      padding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          primary: false,
          child: Panel(
            padding: 14,
            color: context.ink,
            child: Column(
              crossAxisAlignment: .stretch,
              mainAxisSize: .min,
              children: [
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: context.large
                      ? Column(
                          crossAxisAlignment: .start,
                          children: [text, ?action],
                        )
                      : Row(
                          children: [
                            Expanded(child: text),
                            ?action,
                          ],
                        ),
                ),
                if (deadline != null) ...[
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor:
                            (deadline!
                                        .difference(DateTime.now())
                                        .inMilliseconds /
                                    AccountRepository
                                        .undoDuration
                                        .inMilliseconds)
                                .clamp(0, 1),
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            color: context.dark
                                ? context.green.withValues(alpha: .8)
                                : const Color(0xff7ce6d5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
