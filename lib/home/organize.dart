import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/passwords.dart';
import '../repository.dart';
import '../ui/design.dart';
import 'account_details.dart';
import 'widgets/account.card.dart';

class const SecurityReview({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final passwords = {
      for (final entry in repo.entries)
        if (entry.value.password.isNotEmpty) entry.key: entry.value.password,
    };
    final findings = reviewPasswords(passwords);
    return FormPage(context.t('Security review', '安全检查'), [
      const SizedBox(height: 10),
      Panel(
        padding: 0,
        child: OptionRow(
          findings.isEmpty
              ? CupertinoIcons.checkmark_shield
              : CupertinoIcons.exclamationmark_shield,
          passwords.isEmpty
              ? context.t('No passwords saved', '还没有保存密码')
              : findings.isEmpty
              ? context.t('No issues found in these checks', '本次检查未发现问题')
              : context.t(
                  '${findings.length} of ${passwords.length} logins need attention',
                  '${passwords.length} 个账号中有 ${findings.length} 个需要关注',
                ),
          color: findings.isEmpty ? context.green : context.danger,
        ),
      ),
      Message(
        context.t(
          'This device checks for passwords reused here, under 12 characters or made from one repeated character. No passwords are sent out for checks. Change them at each service before updating the saved login.',
          '仅在本机检查密码复用、长度不足 12 位或由单一字符重复组成的情况。请先在相应服务修改密码，再更新本地记录。',
        ),
      ),
      for (final MapEntry(:key, :value) in findings.entries) ...[
        Panel(
          padding: 0,
          child: OptionRow(
            CupertinoIcons.lock,
            repo.get(key)!.label,
            subtitle: value
                .map(
                  (finding) => switch (finding) {
                    .short => context.t('Under 12 characters', '少于 12 位'),
                    .reused => context.t('Reused password', '密码重复使用'),
                    .repeated => context.t('Repeating character', '单一重复字符'),
                  },
                )
                .join(' · '),
            action: () => context.showPage<void>(AccountDetails(key)),
          ),
        ),
        const SizedBox(height: 9),
      ],
    ]);
  }
}

class const OrganizePage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final entries = repo.entries.toList();
    void move(int from, int to) {
      if (from == to) return;
      final order = entries.map((e) => e.key).toList();
      order.insert(to, order.removeAt(from));
      try {
        repo.reorder(order);
      } catch (_) {
        context.alert(
          context.t('Could not save the new order. Try again.', '无法保存新顺序，请重试。'),
        );
      }
    }

    return CupertinoPageScaffold(
      backgroundColor: context.paper,
      navigationBar: CupertinoNavigationBar(
        middle: Text(context.t('Reorder accounts', '调整顺序')),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 610),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Message(
                      context.t(
                        'Drag the handle or use the arrows. This changes the full list on this device.',
                        '拖动手柄或使用箭头，调整此设备上完整列表的顺序。',
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverReorderableList(
                    itemCount: entries.length,
                    onReorderItem: move,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final value = entry.value;
                      final name = '#${index + 1} ${value.label}';
                      final actions = Row(
                        mainAxisSize: .min,
                        children: [
                          ActionIcon(
                            CupertinoIcons.arrow_up,
                            context.t('Move $name up', '上移 $name'),
                            index == 0 ? null : () => move(index, index - 1),
                          ),
                          ActionIcon(
                            CupertinoIcons.arrow_down,
                            context.t('Move $name down', '下移 $name'),
                            index == entries.length - 1
                                ? null
                                : () => move(index, index + 1),
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: SizedBox.square(
                              dimension: 44,
                              child: Icon(
                                CupertinoIcons.line_horizontal_3,
                                semanticLabel: context.t(
                                  'Drag $name',
                                  '拖动 $name',
                                ),
                                color: context.muted,
                              ),
                            ),
                          ),
                        ],
                      );
                      final label = Row(
                        children: [
                          Monogram(value.title, size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name,
                              style: context.type(16, weight: .w500),
                            ),
                          ),
                        ],
                      );
                      final stacked =
                          context.large ||
                          MediaQuery.sizeOf(context).width < 420;
                      return Padding(
                        key: ValueKey(entry.key),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Panel(
                          padding: 12,
                          child: stacked
                              ? Column(
                                  crossAxisAlignment: .end,
                                  children: [label, actions],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: label),
                                    actions,
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
