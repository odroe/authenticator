import 'package:cupertino_ui/cupertino_ui.dart';

import '../platform/device.dart';
import '../repository.dart';
import '../session.dart';
import '../ui/commands.dart';
import '../ui/design.dart';
import '../ui/mark.dart';
import 'account_details.dart';
import 'add.dart';
import 'generator.dart';
import 'library.dart';
import 'organize.dart';
import 'passkeys.dart';
import 'scan.screen.dart';
import 'settings.dart';
import 'sync_page.dart';
import 'widgets/account.card.dart';
import 'widgets/empty.dart';
import 'widgets/navigation.dart';
import 'widgets/notice.dart';

class const HomeScreen({super.key}) extends StatefulWidget {
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState() extends State<HomeScreen> {
  final search = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  Section section = .all;
  LibrarySelection? selected;
  ScrollPositionAlignmentPolicy? reveal;

  @override
  void dispose() {
    search.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void resetScroll() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void select(Section value) {
    setState(() {
      section = value;
      selected = null;
      reveal = null;
    });
    resetScroll();
  }

  void clear() {
    search.clear();
    focus.unfocus();
    select(.all);
  }

  Future<void> add([QrSource? source]) async {
    final key = await context.showPage<String>(AddPage(initial: source));
    if (!mounted || key == null) return;
    clear();
    if (key.isNotEmpty) {
      open(key);
    }
  }

  bool get split => MediaQuery.sizeOf(context).width >= 740 && !context.large;
  void open(String key) {
    focus.unfocus();
    if (split) {
      setState(() => selected = (id: key, isPasskey: false));
    } else {
      context.showPage<void>(AccountDetails(key));
    }
  }

  void openPasskey(Passkey item) {
    focus.unfocus();
    if (split) {
      setState(() => selected = (id: item.id, isPasskey: true));
    } else {
      context.showPage<void>(PasskeyDetails(item));
    }
  }

  void settings() => context.showPage<void>(const SettingsPage());
  void organize() => context.showPage<void>(const OrganizePage());

  @override
  Widget build(BuildContext context) {
    final repo = AccountScope.of(context);
    final session = SessionScope.maybeOf(context);
    final query = search.text.trim();
    final wide = MediaQuery.sizeOf(context).width >= 980 && !context.large;
    final library = Library.filter(
      repo.entries,
      session?.passkeys ?? const [],
      section: section,
      query: query,
      sidebar: wide,
    );
    final Library(:entries, :passkeys, :counts, :length) = library;
    final empty = counts[Section.all] == 0 && section == .all && query.isEmpty;
    final index = library.selectedIndex(selected);
    final current = index < entries.length ? entries[index].key : null;
    final currentKey = length > 0 && current == null
        ? passkeys[index - entries.length]
        : null;
    final detail = split && length != 0;
    void move(int delta) {
      final next = index + delta;
      if (next < 0 || next >= length) return;
      setState(() {
        selected = library.selectionAt(next);
        reveal = delta < 0 ? .keepVisibleAtStart : .keepVisibleAtEnd;
      });
    }

    final canReorder = repo.length > 1 && query.isEmpty && section == .all;
    final showSearch = !empty && (counts[Section.all]! > 0 || query.isNotEmpty);
    void lock() {
      if (session == null) return;
      if (session.policy == .off) {
        context.showPage<void>(const LockPage());
      } else {
        session.lock();
      }
    }

    final shortcuts = <VaultCommand, VoidCallback>{
      if (showSearch)
        VaultCommand.find: () {
          resetScroll();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) focus.requestFocus();
          });
          WidgetsBinding.instance.scheduleFrame();
        },
      VaultCommand.add: () => add(),
      VaultCommand.generate: () =>
          context.showPage<void>(const GeneratorPage()),
      VaultCommand.settings: settings,
      VaultCommand.lock: lock,
    };
    final list = CustomScrollView(
      controller: scroll,
      keyboardDismissBehavior: .onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? 19 : 16,
              wide ? 20 : 10,
              14,
              10,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    if (!wide) ...[
                      const VaultMark(size: 34),
                      const SizedBox(width: 10),
                    ],
                    if (context.large)
                      Expanded(
                        child: Semantics(
                          header: true,
                          label: context.t(
                            'Open Authenticator vault',
                            'Open Authenticator 密码库',
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          wide
                              ? section.title(context)
                              : context.t('Vault', '密码库'),
                          style: context.title,
                          semanticsLabel: wide
                              ? null
                              : context.t(
                                  'Open Authenticator vault',
                                  'Open Authenticator 密码库',
                                ),
                        ),
                      ),
                    if (!wide)
                      ActionIcon(
                        CupertinoIcons.gear_alt,
                        context.t('Settings', '设置'),
                        settings,
                      ),
                    if (!empty)
                      ActionIcon(
                        CupertinoIcons.qrcode_viewfinder,
                        context.t('Scan QR code', '扫描二维码'),
                        () => add(.camera),
                      ),
                    ActionIcon(
                      CupertinoIcons.plus,
                      context.t('Add account', '添加账号'),
                      () => add(),
                      primary: true,
                      size: 24,
                    ),
                  ],
                ),
                if (showSearch) ...[
                  const SizedBox(height: 14),
                  CupertinoSearchTextField(
                    controller: search,
                    focusNode: focus,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    placeholder: context.t('Search your vault', '搜索密码库'),
                    style: context.type(16),
                    placeholderStyle: context.type(16, color: context.muted),
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 8,
                    ),
                    itemColor: context.muted,
                    prefixInsets: const EdgeInsets.only(left: 12),
                    suffixInsets: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: context.surface,
                      border: Border.all(color: context.line),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    onChanged: (_) {
                      setState(() {
                        selected = null;
                        reveal = null;
                      });
                      resetScroll();
                    },
                    onSubmitted: (_) {
                      if (current != null) {
                        open(current);
                      } else if (currentKey != null) {
                        openPasskey(currentKey);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!wide && !empty)
          SliverToBoxAdapter(child: Filters(section, select)),
        if (repo.needsCleanup)
          SliverToBoxAdapter(
            child: OptionRow(
              CupertinoIcons.exclamationmark_shield,
              context.t('Older unencrypted files remain', '旧版未加密文件仍待清理'),
              subtitle: context.t('Open settings for details.', '打开设置查看处理方式。'),
              action: settings,
              color: context.danger,
            ),
          ),
        if (session?.sync != null)
          SliverToBoxAdapter(
            child: ListenableBuilder(
              listenable: session!.sync!,
              builder: (context, _) {
                final sync = session.sync!;
                if (!sync.enabled ||
                    sync.error == null && sync.conflicts.isEmpty)
                  return const SizedBox.shrink();
                return OptionRow(
                  CupertinoIcons.cloud,
                  syncStatus(context, sync),
                  action: () => context.showPage<void>(SyncPage(sync)),
                  color: context.danger,
                );
              },
            ),
          ),
        if (empty)
          _EmptyArea(child: Welcome(() => add(), () => add(.camera)))
        else ...[
          if (section == .passkeys && query.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    if (session?.passkeyError == true)
                      CupertinoButton(
                        onPressed: session!.refreshPasskeys,
                        child: Text(
                          context.t('Retry loading passkeys', '重试加载通行密钥'),
                        ),
                      ),
                    PasskeyGuide(compact: passkeys.isNotEmpty),
                  ],
                ),
              ),
            ),
          if (entries.isEmpty &&
              passkeys.isEmpty &&
              (section != .passkeys || query.isNotEmpty))
            _EmptyArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      Icon(
                        query.isNotEmpty ? CupertinoIcons.search : section.icon,
                        size: 42,
                        color: context.muted,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        query.isNotEmpty
                            ? context.t('No matches', '未找到匹配项')
                            : context.t('No items here yet', '此分类暂无条目'),
                        style: context.type(21, weight: .w600),
                        textAlign: TextAlign.center,
                      ),
                      CupertinoButton(
                        onPressed: clear,
                        child: Text(
                          query.isNotEmpty
                              ? context.t('Clear search', '清除搜索')
                              : context.t('Show all items', '显示全部'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 19,
                  vertical: 3,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.t(
                          '${length} ${length == 1 ? 'item' : 'items'}',
                          '共 ${length} 项',
                        ),
                        style: context.caption,
                      ),
                    ),
                    if (canReorder)
                      ActionIcon(
                        CupertinoIcons.arrow_up_arrow_down,
                        context.t('Reorder accounts', '调整顺序'),
                        organize,
                        size: 17,
                      )
                    else
                      const SizedBox(height: 35),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: length,
                itemBuilder: (_, row) {
                  final active = detail && index == row;
                  final entry = row < entries.length ? entries[row] : null;
                  final item = entry == null
                      ? passkeys[row - entries.length]
                      : null;
                  return Builder(
                    key: ValueKey(entry?.key ?? item!.id),
                    builder: (context) {
                      final policy = reveal;
                      if (active && policy != null) {
                        reveal = null;
                        // Use the row's context, not the entire lazy sliver.
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (context.mounted) {
                            Scrollable.ensureVisible(
                              context,
                              alignmentPolicy: policy,
                            );
                          }
                        });
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: entry != null
                            ? AccountCard(
                                entry.value,
                                accountKey: entry.key,
                                hasPasskey: library.linked.contains(entry.key),
                                selected: active,
                                showCode: !detail || section == .codes,
                                open: () => open(entry.key),
                              )
                            : PasskeyRow(
                                item!,
                                selected: active,
                                open: () => openPasskey(item),
                              ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ],
        if (session != null &&
            session.policy == .off &&
            !wide &&
            section == .all &&
            query.isEmpty &&
            repo.store.setting('lockHint') != 'hidden')
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Panel(
                padding: 0,
                child: OptionRow(
                  CupertinoIcons.lock_shield,
                  context.t('Set up app lock', '启用应用锁'),
                  subtitle: context.t(
                    'Require device verification to reopen.',
                    '再次打开时验证设备身份。',
                  ),
                  action: () => context.showPage<void>(const LockPage()),
                  trailing: ActionIcon(
                    CupertinoIcons.xmark,
                    context.t('Dismiss suggestion', '关闭提示'),
                    () => setState(
                      () => repo.store.setSetting('lockHint', 'hidden'),
                    ),
                    size: 15,
                  ),
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: repo.undoLabel == null ? 18 : 108),
        ),
      ],
    );

    return VaultShortcuts(
      shortcuts,
      clear: query.isNotEmpty || section != .all ? clear : null,
      step: detail && !search.value.composing.isValid ? move : null,
      child: Focus(
        autofocus: true,
        child: CupertinoPageScaffold(
          backgroundColor: context.paper,
          child: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Row(
                  children: [
                    if (wide) ...[
                      SizedBox(
                        width: 218,
                        child: Sidebar(section, counts, select),
                      ),
                      ColoredBox(
                        color: context.line,
                        child: const SizedBox(
                          width: 1,
                          height: double.infinity,
                        ),
                      ),
                    ],
                    if (detail) ...[
                      SizedBox(width: wide ? 344 : 322, child: list),
                      ColoredBox(
                        color: context.line,
                        child: const SizedBox(
                          width: 1,
                          height: double.infinity,
                        ),
                      ),
                      Expanded(
                        child: currentKey != null
                            ? PasskeyDetails(
                                currentKey,
                                inline: true,
                                key: ValueKey(currentKey.id),
                              )
                            : AccountDetails(
                                current!,
                                inline: true,
                                key: ValueKey(current),
                              ),
                      ),
                    ] else
                      Expanded(child: list),
                  ],
                ),
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: UndoNotice(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Let text wrap at the real column width, including at accessibility sizes.
class const _EmptyArea({required final Widget child}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) => SliverToBoxAdapter(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              (constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent)
                  .clamp(0.0, double.infinity),
        ),
        child: child,
      ),
    ),
  );
}
