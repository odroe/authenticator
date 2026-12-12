import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import 'app.dart';
import 'platform/device.dart';
import 'session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Startup());
}

class const Startup({super.key}) extends StatefulWidget {
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState() extends State<Startup> with WidgetsBindingObserver {
  final session = VaultSession(Device.prepare);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    vaultPlatform.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'lock':
          session.lock();
        case 'accountChanged':
          await session.sync?.accountChanged();
      }
    });
    unawaited(session.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      session.lifecycle(state);

  @override
  void dispose() {
    vaultPlatform.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Application(session);
}
