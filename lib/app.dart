import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

import 'home/home.screen.dart';
import 'repository.dart';
import 'session.dart';
import 'ui/commands.dart';
import 'ui/design.dart';
import 'ui/mark.dart';

class const Application(final VaultSession session, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      SessionScope(notifier: session, child: const _Root());
}

class const _Root() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context)!;
    final repository = session.repository;
    // Separate navigators ensure a relock also discards dialogs, deferred
    // routes, text selection overlays and back navigation to secrets.
    final app = CupertinoApp(
      navigatorKey: GlobalObjectKey<NavigatorState>(repository ?? session),
      title: 'Open Authenticator',
      debugShowCheckedModeBanner: false,
      theme: const CupertinoThemeData(
        primaryColor: CupertinoDynamicColor.withBrightness(
          color: Color(0xff5244d9),
          darkColor: Color(0xffafaaff),
        ),
        scaffoldBackgroundColor: CupertinoDynamicColor.withBrightness(
          color: Color(0xfff6f7fb),
          darkColor: Color(0xff11121b),
        ),
      ),
      localizationsDelegates: const [
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('zh')],
      builder: (context, child) => AppCommands(
        session,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: session.covered,
              child: Offstage(offstage: session.covered, child: child),
            ),
            if (session.covered)
              ColoredBox(
                color: context.paper,
                child: const Center(child: VaultMark(size: 74)),
              ),
          ],
        ),
      ),
      home: repository == null ? const _Gate() : const HomeScreen(),
    );
    return AccountScope(notifier: repository, child: app);
  }
}

class const _Gate() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final session = SessionScope.maybeOf(context)!;
    final locked = session.status == .locked;
    return CupertinoPageScaffold(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 370),
              child: Column(
                children: [
                  const VaultMark(size: 78),
                  const SizedBox(height: 24),
                  if (session.status == .opening)
                    const CupertinoActivityIndicator()
                  else ...[
                    Text(
                      switch (session.status) {
                        .locked => context.t('Vault locked', '密码库已锁定'),
                        .keychainUnavailable => context.t(
                          'Keychain unavailable',
                          '钥匙串暂不可用',
                        ),
                        _ => context.t('Vault unavailable', '无法打开密码库'),
                      },
                      textAlign: TextAlign.center,
                      style: context.title,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      switch (session.status) {
                        .locked when session.authFailed => context.t(
                          'Device verification is unavailable. Check your screen lock settings and try again.',
                          '系统验证暂时不可用。请检查设备锁屏设置后重试。',
                        ),
                        .locked => context.t(
                          'Use your device to unlock Open Authenticator.',
                          '通过系统身份验证打开 Open Authenticator。',
                        ),
                        .keychainUnavailable => context.t(
                          'The system cannot access protected keys right now. Unlock your device and return to the app to retry. Keep the app and its data.',
                          '系统暂时无法访问受保护的密钥。请解锁设备再回到应用，系统会自动重试。请保留应用和数据。',
                        ),
                        .locationBlocked => context.t(
                          'The private and shared vault locations could not be reconciled. Keep both copies. Use the original signed version with the same App Group and Keychain access.',
                          '无法确认本机和共享密码库的位置。请保留两处数据，使用有相同应用组和钥匙串访问权限的原签名版本。',
                        ),
                        _ => context.t(
                          'Could not verify this vault or finish importing older accounts. Unlock your device and retry. Do not uninstall or clear app data.',
                          '无法验证密码库或完成旧账号迁移。请解锁设备后重试，切勿卸载应用或清除数据。',
                        ),
                      },
                      textAlign: TextAlign.center,
                      style: context.type(16, color: context.muted),
                    ),
                    const SizedBox(height: 26),
                    PrimaryButton(
                      locked
                          ? context.t('Unlock', '解锁')
                          : context.t('Try again', '重试'),
                      () => session.start(
                        reason: locked
                            ? context.t('Unlock your vault', '解锁密码库')
                            : null,
                      ),
                      busy: session.busy,
                      icon: locked
                          ? CupertinoIcons.lock_open
                          : CupertinoIcons.arrow_clockwise,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
