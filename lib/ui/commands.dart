import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import '../repository.dart';
import '../session.dart';
import 'design.dart';

class const VaultCommand(final LogicalKeyboardKey key) extends Intent {
  static const add = VaultCommand(LogicalKeyboardKey.keyN);
  static const find = VaultCommand(LogicalKeyboardKey.keyF);
  static const generate = VaultCommand(LogicalKeyboardKey.keyG);
  static const settings = VaultCommand(LogicalKeyboardKey.comma);
  static const lock = VaultCommand(LogicalKeyboardKey.keyL);
  SingleActivator get shortcut {
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return SingleActivator(key, meta: apple, control: !apple);
  }
}

/// Scope navigation commands to the vault. Editors and dialogs keep their
/// own focus and text shortcuts.
class const VaultShortcuts(
  final Map<VaultCommand, VoidCallback> commands, {
  required final Widget child,
  final VoidCallback? clear,
  final ValueChanged<int>? step,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      VaultCommand: CallbackAction<VaultCommand>(
        onInvoke: (command) {
          commands[command]?.call();
          return null;
        },
      ),
    },
    child: CallbackShortcuts(
      bindings: {
        for (final entry in commands.entries) entry.key.shortcut: entry.value,
        if (clear != null)
          const SingleActivator(LogicalKeyboardKey.escape): clear!,
        if (step != null) ...{
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => step!(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => step!(-1),
        },
      },
      child: child,
    ),
  );
}

/// The lock shortcut must also work from an editor or confirmation dialog.
class const AppCommands(
  final VaultSession session, {
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final content = CallbackShortcuts(
      bindings: {
        if (session.status == .ready && session.policy != .off)
          VaultCommand.lock.shortcut: session.lock,
      },
      child: child,
    );
    return defaultTargetPlatform == TargetPlatform.macOS
        ? _MacMenu(session, child: content)
        : content;
  }
}

class const _MacMenu(final VaultSession session, {required final Widget child})
    extends StatefulWidget {
  @override
  State<_MacMenu> createState() => _MacMenuState();
}

class _MacMenuState() extends State<_MacMenu> {
  bool inPage = false;

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final unlocked = session.status == .ready && !session.covered;
    final canLock = session.policy != .off;
    final canFind =
        unlocked &&
        (AccountScope.of(context).length > 0 || session.passkeys.isNotEmpty);

    PlatformMenuItem command(String label, VaultCommand intent) =>
        PlatformMenuItem(
          label: label,
          shortcut: intent.shortcut,
          onSelectedIntent:
              unlocked && !inPage && (intent != VaultCommand.find || canFind)
              ? intent
              : null,
        );

    PlatformMenuItem editing(
      String label,
      LogicalKeyboardKey key,
      Intent intent, {
      bool shift = false,
    }) => PlatformMenuItem(
      label: label,
      shortcut: SingleActivator(key, meta: true, shift: shift),
      onSelectedIntent: unlocked ? intent : null,
    );

    return NotificationListener<NavigationNotification>(
      onNotification: (notice) {
        if (inPage != notice.canHandlePop)
          setState(() => inPage = notice.canHandlePop);
        return false;
      },
      child: PlatformMenuBar(
        menus: [
          PlatformMenu(
            label: 'Open Authenticator',
            menus: [
              const PlatformProvidedMenuItem(type: .about),
              command(context.t('Settings…', '设置…'), VaultCommand.settings),
              const PlatformMenuItemGroup(
                members: [PlatformProvidedMenuItem(type: .servicesSubmenu)],
              ),
              const PlatformProvidedMenuItem(type: .hide),
              const PlatformProvidedMenuItem(type: .hideOtherApplications),
              const PlatformProvidedMenuItem(type: .showAllApplications),
              const PlatformMenuItemGroup(
                members: [PlatformProvidedMenuItem(type: .quit)],
              ),
            ],
          ),
          PlatformMenu(
            label: context.t('Vault', '密码库'),
            menus: [
              command(context.t('Add Account…', '添加账号…'), VaultCommand.add),
              command(context.t('Find Account', '查找账号'), VaultCommand.find),
              command(
                context.t('Generate Password…', '生成密码…'),
                VaultCommand.generate,
              ),
              if (canLock)
                PlatformMenuItem(
                  label: context.t('Lock Now', '立即锁定'),
                  shortcut: VaultCommand.lock.shortcut,
                  onSelected: unlocked ? session.lock : null,
                )
              else
                command(
                  context.t('Set Up App Lock…', '启用应用锁…'),
                  VaultCommand.lock,
                ),
            ],
          ),
          PlatformMenu(
            label: context.t('Edit', '编辑'),
            menus: [
              PlatformMenuItemGroup(
                members: [
                  editing(
                    context.t('Undo', '撤销'),
                    LogicalKeyboardKey.keyZ,
                    const UndoTextIntent(.keyboard),
                  ),
                  editing(
                    context.t('Redo', '重做'),
                    LogicalKeyboardKey.keyZ,
                    const RedoTextIntent(.keyboard),
                    shift: true,
                  ),
                ],
              ),
              editing(
                context.t('Cut', '剪切'),
                LogicalKeyboardKey.keyX,
                const CopySelectionTextIntent.cut(.keyboard),
              ),
              editing(
                context.t('Copy', '复制'),
                LogicalKeyboardKey.keyC,
                CopySelectionTextIntent.copy,
              ),
              editing(
                context.t('Paste', '粘贴'),
                LogicalKeyboardKey.keyV,
                const PasteTextIntent(.keyboard),
              ),
              editing(
                context.t('Select All', '全选'),
                LogicalKeyboardKey.keyA,
                const SelectAllTextIntent(.keyboard),
              ),
            ],
          ),
          PlatformMenu(
            label: context.t('Window', '窗口'),
            menus: const [
              PlatformProvidedMenuItem(type: .minimizeWindow),
              PlatformProvidedMenuItem(type: .zoomWindow),
              PlatformProvidedMenuItem(type: .toggleFullScreen),
              PlatformProvidedMenuItem(type: .arrangeWindowsInFront),
            ],
          ),
        ],
        child: widget.child,
      ),
    );
  }
}
