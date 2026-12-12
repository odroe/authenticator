import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../repository.dart';
import '../storage/account_store.dart';
import 'device.dart';

class AppleCloud() {
  Future<Map<String, String>> enroll() async =>
      (await vaultPlatform.invokeMapMethod<String, String>('enroll'))!;

  Future<List<ReplicaRecord>> exchange(
    Map<String, String> account,
    Iterable<ReplicaRecord> changes,
  ) async {
    final values = await vaultPlatform.invokeListMethod<Map>('sync', {
      ...account,
      'changes': changes.map((e) => e.toMap()).toList(),
    });
    return [
      for (final row in values!)
        ReplicaRecord(
          row['id'] as String,
          row['revision'] as String,
          row['body'] as String,
        ),
    ];
  }

  Future<void> cancel() => vaultPlatform.invokeMethod<void>('cancelSync');
}

/// The encrypted database owns the queue, including tombstones. Only the
/// unlocked session owns a retry timer and plaintext conflict previews.
class VaultSync(final AccountRepository repository, final AppleCloud cloud)
    extends ChangeNotifier {
  late final AccountStore _store = repository.store;
  bool get enabled => _store.setting('sync') == 'on';
  DateTime? get lastSync =>
      DateTime.tryParse(_store.setting('lastSync') ?? '')?.toLocal();
  int get pending => _store.pendingRecords.length;
  bool busy = false;
  String? error;
  List<SyncConflict> conflicts = [];
  Timer? _timer;
  int _generation = 0;
  bool _applying = false;
  bool _disposed = false;

  void start() {
    repository.addListener(_changed);
    if (enabled) unawaited(run());
  }

  void _changed() {
    if (_disposed || _applying || !enabled || busy) return;
    _schedule(const Duration(seconds: 2));
    notifyListeners();
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, run);
  }

  void disable() {
    _store.setSetting('sync', 'off');
    _stop();
    error = null;
    notifyListeners();
  }

  void _stop() {
    _generation++;
    _timer?.cancel();
    if (busy) unawaited(cloud.cancel());
    busy = false;
    conflicts = [];
  }

  Future<void> run({bool enable = false}) async {
    if (_disposed || busy || !(enable || enabled)) return;
    final generation = _generation;
    _timer?.cancel();
    busy = true;
    error = null;
    notifyListeners();
    try {
      final saved = _store.setting('replica');
      final account = saved == null
          ? await cloud.enroll()
          : (jsonDecode(saved) as Map).cast<String, String>();
      if (generation != _generation) return;
      if (saved == null) _store.setSetting('replica', jsonEncode(account));
      if (enable) _store.setSetting('sync', 'on');
      final sent = _store.pendingRecords;
      final incoming = await cloud.exchange(account, sent.values);
      if (generation != _generation) return;
      conflicts = _store.reconcile(sent, incoming);
      _refresh();
    } on PlatformException catch (e) {
      if (generation == _generation) error = e.code;
    } catch (_) {
      if (generation == _generation) error = 'unavailable';
    } finally {
      if (generation == _generation) {
        busy = false;
        if (enabled) {
          _schedule(
            error == null && pending > conflicts.length
                ? const Duration(seconds: 2)
                : const Duration(minutes: 2),
          );
        }
        notifyListeners();
      }
    }
  }

  void _refresh() {
    _applying = true;
    try {
      repository.refresh();
    } finally {
      _applying = false;
    }
  }

  void resolve(SyncConflict conflict, {required bool keepLocal}) {
    if (busy || !conflicts.contains(conflict))
      throw StateError('Refresh conflicts.');
    _store.resolve(conflict, keepLocal: keepLocal);
    conflicts.remove(conflict);
    _refresh();
    notifyListeners();
    unawaited(run());
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    repository.removeListener(_changed);
    super.dispose();
  }
}
