import 'package:cupertino_ui/cupertino_ui.dart';

import '../../session.dart';
import '../../ui/design.dart';
import '../../ui/mark.dart';
import '../generator.dart';
import '../library.dart';
import '../organize.dart';
import '../settings.dart';

class const Sidebar(
  final Section selected,
  final Map<Section, int> counts,
  final ValueChanged<Section> select, {
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context);
    return ColoredBox(
      color: context.dark ? const Color(0xff171823) : const Color(0xffeef0f7),
      child: CustomScrollView(
        primary: false,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 23, 12, 0),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 0, 0, 15),
                  child: Row(
                    children: [
                      const VaultMark(size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Open\nAuthenticator',
                          style: context
                              .type(16, weight: .w700, spacing: -.45)
                              .copyWith(height: 1.12),
                        ),
                      ),
                    ],
                  ),
                ),
                _Caption(context.t('Library', '密码库')),
                for (final section in Section.available)
                  _MenuButton(
                    section.icon,
                    section.title(context),
                    () => select(section),
                    selected: section == selected,
                    count: counts[section],
                  ),
                _Caption(context.t('Tools', '工具')),
                _MenuButton(
                  CupertinoIcons.wand_stars,
                  context.t('Generator', '密码生成器'),
                  () => context.showPage<void>(const GeneratorPage()),
                ),
                _MenuButton(
                  CupertinoIcons.checkmark_shield,
                  context.t('Security review', '安全检查'),
                  () => context.showPage<void>(const SecurityReview()),
                ),
              ],
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 28, 12, 16),
              child: Column(
                mainAxisAlignment: .end,
                children: [
                  if (session != null)
                    _MenuButton(
                      CupertinoIcons.lock_shield,
                      session.policy == .off
                          ? context.t('Set up app lock', '启用应用锁')
                          : context.t('Lock now', '立即锁定'),
                      session.policy == .off
                          ? () => context.showPage<void>(const LockPage())
                          : session.lock,
                    ),
                  _MenuButton(
                    CupertinoIcons.gear_alt,
                    context.t('Settings', '设置'),
                    () => context.showPage<void>(const SettingsPage()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class const _Caption(final String title) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 20, 8, 6),
    child: Text(
      title.toUpperCase(),
      style: context.type(12, color: context.muted, weight: .w600, spacing: .7),
    ),
  );
}

class const _MenuButton(
  final IconData icon,
  final String title,
  final VoidCallback action, {
  final bool selected = false,
  final int? count,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = selected ? context.accent : context.ink;
    return Semantics(
      selected: selected,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 1),
        onPressed: action,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected ? context.surface : null,
            boxShadow: selected
                ? [
                    const BoxShadow(
                      color: Color(0x0e343752),
                      blurRadius: 9,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Icon(icon, color: selected ? color : context.muted, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: context.type(
                    15,
                    color: color,
                    weight: selected ? .w600 : .w500,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 3),
                Text(
                  '$count',
                  style: context.type(
                    13,
                    color: selected ? color : context.muted,
                    weight: .w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class const Filters(
  final Section selected,
  final ValueChanged<Section> select, {
  super.key,
}) extends StatefulWidget {
  @override
  State<Filters> createState() => _FiltersState();
}

class _FiltersState() extends State<Filters> {
  final active = GlobalKey();

  @override
  void initState() {
    super.initState();
    reveal(animate: false);
  }

  @override
  void didUpdateWidget(Filters oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) reveal(animate: true);
  }

  void reveal({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = active.currentContext;
      if (target == null) return;
      Scrollable.of(target, axis: Axis.horizontal).position.ensureVisible(
        target.findRenderObject()!,
        alignment: .5,
        curve: Curves.easeOutCubic,
        duration: animate && !MediaQuery.disableAnimationsOf(target)
            ? const Duration(milliseconds: 220)
            : Duration.zero,
      );
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    primary: false,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Row(
      children: [
        for (final section in Section.available)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              key: widget.selected == section ? active : null,
              selected: widget.selected == section,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                borderRadius: BorderRadius.circular(22),
                color: widget.selected == section
                    ? context.tint
                    : context.surface,
                onPressed: () => widget.select(section),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    Icon(
                      section.icon,
                      size: 17,
                      color: widget.selected == section
                          ? context.accent
                          : context.muted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      section.title(context),
                      style: context.type(
                        15,
                        weight: .w600,
                        color: widget.selected == section
                            ? context.accent
                            : context.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
