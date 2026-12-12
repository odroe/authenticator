import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

import 'app.dart';
import 'platform/device.dart';
import 'session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final name in ['SQLCipher', if (Platform.isAndroid) 'OpenSSL']) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/licenses/$name.txt'));
    }
  });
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
