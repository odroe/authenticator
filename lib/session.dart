import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'platform/device.dart';
import 'repository.dart';
import 'platform/sync.dart';
import 'storage/vault_files.dart';

enum VaultStatus() {
  opening,
  locked,
  ready,
  unavailable,
  keychainUnavailable,
  locationBlocked,
}

/// Owns the database lifetime. A lock invalidates ongoing opens and destroys
/// the navigator, decrypted snapshots, passkey descriptors and undo state.
class VaultSession(final Future<DeviceAccess> Function() _prepare)
    extends ChangeNotifier {
  DeviceAccess? _device;
  VaultSync? sync;
  AccountRepository? _repository;
  AccountRepository? get repository => _repository;
  VaultStatus status = .opening;
  LockAfter policy = .off;
  bool covered = false;
  bool busy = false;
  bool authFailed = false;
  bool passkeyError = false;
  bool get appleServices => _device?.appleServices ?? false;
  bool get supportsPasskeys => _device?.supportsPasskeys ?? false;
  List<Passkey> passkeys = const [];
  Timer? _timeout;
  DateTime? _left;
  int _generation = 0;
  int _passkeyRequest = 0;
  bool _disposed = false;

  Future<void> start({String? reason}) async {
    if (busy || status == .ready) return;
    final generation = _generation;
    busy = true;
    authFailed = false;
    notifyListeners();
    try {
      final device = _device ??= await _prepare();
      policy = await device.readPolicy();
      if (_generation != generation) return;
      if (policy != .off) {
        status = .locked;
        if (reason == null) return;
        try {
          if (!await device.authenticate(reason)) return;
        } catch (_) {
          authFailed = true;
          return;
        }
      }
      if (_generation != generation) return;
      final key = await device.databaseKey();
      if (_generation != generation) return;
      final store = await device.files.open(key);
      if (_generation != generation) {
        store.close();
        return;
      }
      try {
        _repository = AccountRepository(store);
      } catch (_) {
        store.close();
        rethrow;
      }
      status = .ready;
      if (appleServices) sync = VaultSync(_repository!, AppleCloud())..start();
      unawaited(refreshPasskeys());
    } on VaultLocationError {
      if (_generation == generation) status = .locationBlocked;
    } catch (error) {
      // flutter_secure_storage_darwin reports errSecInteractionNotAllowed
      // as OSStatus in details. Never treat this as a missing key.
      if (_generation == generation) {
        status = error is PlatformException && error.details == -25308
            ? .keychainUnavailable
            : .unavailable;
      }
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> changePolicy(LockAfter value, String reason) async {
    if (busy || status != .ready) return false;
    final generation = _generation;
    busy = true;
    notifyListeners();
    try {
      if (!await _device!.authenticate(reason) || generation != _generation)
        return false;
      await _device!.savePolicy(value);
      if (_generation != generation) return false;
      policy = value;
      return true;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshPasskeys() async {
    if (!supportsPasskeys || status != .ready) return;
    final request = ++_passkeyRequest;
    try {
      final list = await _device!.passkeys();
      if (request != _passkeyRequest) return;
      passkeys = list;
      passkeyError = false;
    } catch (_) {
      if (request != _passkeyRequest) return;
      passkeys = const [];
      passkeyError = true;
    }
    notifyListeners();
  }

  Future<void> deletePasskey(Passkey passkey) async {
    if (status != .ready) return;
    final generation = _generation;
    await _device!.deletePasskey(passkey.id);
    if (_generation != generation) return;
    // A list request started during system authentication can finish later.
    _passkeyRequest++;
    passkeys = passkeys.where((p) => p.id != passkey.id).toList();
    notifyListeners();
  }

  void lifecycle(AppLifecycleState state) {
    covered = state != .resumed;
    if (state == .resumed) {
      final elapsed = _left == null
          ? Duration.zero
          : DateTime.now().difference(_left!);
      _timeout?.cancel();
      if (_left != null &&
          policy.delay != null &&
          (elapsed.isNegative || elapsed >= policy.delay!)) {
        lock();
      }
      _left = null;
      // Re-read the policy without starting an authentication prompt.
      if (status == .keychainUnavailable) unawaited(start());
      if (appleServices && status == .ready) {
        try {
          _repository!.refreshExternalChanges();
        } catch (_) {
          _release();
          status = .unavailable;
        }
      }
      unawaited(sync?.run());
      unawaited(refreshPasskeys());
    } else if (state == .hidden ||
        state == .paused ||
        state == .detached ||
        state == .inactive && Platform.isMacOS && status == .ready && !busy) {
      if (_left == null && policy.delay != null) {
        _left = DateTime.now();
        if (policy == .immediately || state == .detached) {
          lock();
        } else {
          _timeout = Timer(policy.delay!, lock);
        }
      }
    }
    notifyListeners();
  }

  void lock() {
    if (policy == .off) return;
    _release();
    status = .locked;
    notifyListeners();
  }

  void _release() {
    _generation++;
    _passkeyRequest++;
    _timeout?.cancel();
    // Native sheets live outside the Flutter navigator.
    if (_repository != null && supportsPasskeys) {
      unawaited(_device!.closePasskeySession());
    }
    sync?.dispose();
    sync = null;
    _repository?.dispose();
    _repository = null;
    passkeys = const [];
  }

  @override
  void dispose() {
    _disposed = true;
    _release();
    super.dispose();
  }
}

class const SessionScope({
  required super.notifier,
  required super.child,
  super.key,
}) extends InheritedNotifier<VaultSession> {
  static VaultSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionScope>()?.notifier;
}
