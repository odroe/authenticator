import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

import 'home/home.screen.dart';
import 'repository.dart';
import 'session.dart';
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
      key: ObjectKey(repository),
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
      builder: (context, child) => Stack(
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
      home: repository == null ? const _Gate() : const HomeScreen(),
    );
    return repository == null
        ? app
        : AccountScope(notifier: repository, child: app);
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
                      locked
                          ? context.t('Vault locked', '密码库已锁定')
                          : context.t('Vault unavailable', '无法打开密码库'),
                      textAlign: TextAlign.center,
                      style: context.title,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      locked
                          ? (session.authFailed
                                ? context.t(
                                    'Device verification is unavailable. Check your screen lock settings and try again.',
                                    '系统验证暂时不可用。请检查设备锁屏设置后重试。',
                                  )
                                : context.t(
                                    'Use your device to unlock Open Authenticator.',
                                    '通过系统身份验证打开 Open Authenticator。',
                                  ))
                          : context.t(
                              'Your vault could not be opened or verified. Unlock your device and try again. Keep the app and its data installed.',
                              '无法读取或验证数据。请解锁设备后重试，保留应用和原有数据。',
                            ),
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
