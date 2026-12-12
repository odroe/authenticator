import 'package:cupertino_ui/cupertino_ui.dart';

import '../../repository.dart';
import '../../ui/design.dart';

class const UndoNotice({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final label = repo.undoLabel;
    if (label == null) return const SizedBox.shrink();
    final ink = context.surface;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            primary: false,
            child: Panel(
              padding: 12,
              color: context.ink,
              child: Row(
                children: [
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      context.t(
                        'Deleted $label · 12s to undo',
                        '已删除 $label · 12 秒内可撤销',
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.type(15, color: ink, weight: .w500),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    onPressed: () {
                      try {
                        repo.undo();
                      } catch (_) {
                        context.alert(
                          context.t('Unable to undo deletion', '无法撤销删除'),
                        );
                      }
                    },
                    child: Text(
                      context.t('Undo', '撤销'),
                      style: context.type(16, color: ink, weight: .w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
