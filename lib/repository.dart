import 'dart:async';
import 'dart:collection';

import 'package:cupertino_ui/cupertino_ui.dart';

import 'entities/account.dart';
import 'storage/account_store.dart';

typedef AccountEntry = MapEntry<String, Account>;

class AccountRepository(final AccountStore store) extends ChangeNotifier {
  int _version = store.dataVersion;
  final Map<String, Account> _items = store.accounts;
  // Migration runs once, before the unlocked session takes ownership.
  late final bool needsCleanup = (store.setting('cleanup') ?? '[]') != '[]';
  late final bool migrated = store.setting('migrated') == 'true';

  UnmodifiableMapView<String, Account> get items => UnmodifiableMapView(_items);
  Iterable<AccountEntry> get entries => _items.entries;
  Iterable<Account> get values => _items.values;
  int get length => _items.length;
  Account? get(String key) => _items[key];

  String? matchingKey(Account account) {
    final matches = entries.where((e) => e.value.labels == account.labels);
    if (matches.take(2).length > 1)
      throw StateError('Multiple matching accounts.');
    return matches.firstOrNull?.key;
  }

  String add(Account value) {
    final key = randomId();
    _insert({key: value});
    return key;
  }

  void importNew(Iterable<Account> selected) =>
      _insert({for (final account in selected) randomId(): account});

  void _insert(Map<String, Account> records) {
    if (records.isEmpty) return;
    store.insertNewBatch(records);
    _items.addAll(records);
    notifyListeners();
  }

  void replace(String key, Account expected, Account value) {
    store.replaceIfUnchanged(key, expected, value);
    _items[key] = value;
    notifyListeners();
  }

  void advanceHotp(String key, Account expected) {
    replace(key, expected, expected.withOtp(expected.otp!.next()));
  }

  void reorder(List<String> keys) {
    store.reorder(keys);
    final reordered = {for (final key in keys) key: _items[key]!};
    _items
      ..clear()
      ..addAll(reordered);
    notifyListeners();
  }

  static const undoDuration = Duration(seconds: 12);
  Timer? _timer;
  ({String key, Account account, int index, DateTime deadline})? _deleted;
  String? get undoLabel => _deleted?.account.label;
  DateTime? get undoDeadline => _deleted?.deadline;

  void delete(String key, Account expected) {
    final index = store.delete(key, expected);
    _items.remove(key);
    _timer?.cancel();
    _deleted = (
      key: key,
      account: expected,
      index: index,
      deadline: DateTime.now().add(undoDuration),
    );
    _timer = Timer(undoDuration, forgetDeletion);
    notifyListeners();
  }

  void forgetDeletion() {
    _timer?.cancel();
    _deleted = null;
    notifyListeners();
  }

  void undo() {
    final pending = _deleted;
    if (pending == null || !DateTime.now().isBefore(pending.deadline)) {
      forgetDeletion();
      throw StateError('Undo expired.');
    }
    store.restore(pending.key, pending.account, pending.index);
    _timer?.cancel();
    _deleted = null;
    refresh();
  }

  void refreshExternalChanges() {
    final version = store.dataVersion;
    if (version == _version) return;
    refresh();
    _version = version;
  }

  void refresh() {
    final current = store.accounts;
    _items
      ..clear()
      ..addAll(current);
    notifyListeners();
  }

  /// Mirror only committed inserts, edits and deletions. Existing positions
  /// stay stable and new accounts append in the transaction's insertion order.
  void applyReplica(ReplicaUpdates updates) {
    if (updates.isEmpty) return;
    for (final MapEntry(:key, :value) in updates.entries) {
      if (value == null) {
        _items.remove(key);
      } else {
        _items[key] = value;
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _deleted = null;
    _items.clear();
    store.close();
    super.dispose();
  }
}

/// Lives above the unlocked navigator. Locking disposes every sensitive route
/// and the repository, including any in-memory undo.
class const AccountScope({
  required super.notifier,
  required super.child,
  super.key,
}) extends InheritedNotifier<AccountRepository> {
  static AccountRepository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()!.notifier!;

  static AccountRepository read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountScope>()!.notifier!;
}
