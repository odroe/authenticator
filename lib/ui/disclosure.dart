import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../session.dart';

/// Revealing a saved secret never persists across an app switch or timeout.
mixin TemporaryDisclosure<T extends StatefulWidget> on State<T> {
  Timer? _expiry;
  bool get revealed => _expiry != null;

  void conceal() {
    _expiry?.cancel();
    _expiry = null;
  }

  void toggleDisclosure() => setState(() {
    if (revealed) {
      conceal();
    } else {
      _expiry = Timer(const Duration(seconds: 20), () => setState(conceal));
    }
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (SessionScope.maybeOf(context)?.covered == true) conceal();
  }

  @override
  void dispose() {
    conceal();
    super.dispose();
  }
}
