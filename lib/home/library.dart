import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../entities/account.dart';
import '../platform/device.dart';
import '../repository.dart';
import '../ui/design.dart';

enum Section(final IconData icon, final String english, final String chinese) {
  all(CupertinoIcons.square_grid_2x2, 'All items', '全部'),
  favorites(CupertinoIcons.star, 'Favorites', '收藏'),
  passwords(CupertinoIcons.lock, 'Passwords', '密码'),
  codes(CupertinoIcons.timer, 'Codes', '验证码'),
  passkeys(
    CupertinoIcons.person_crop_circle_badge_checkmark,
    'Passkeys',
    '通行密钥',
  ),
  recovery(CupertinoIcons.doc_text, 'Recovery codes', '恢复码');

  String title(BuildContext context) => context.t(english, chinese);
  bool includes(Account item) => switch (this) {
    all => true,
    favorites => item.favorite,
    passwords => item.password.isNotEmpty,
    codes => item.otp != null,
    passkeys => false,
    recovery => item.recoveryCodes.isNotEmpty,
  };

  static Iterable<Section> get available =>
      values.where((s) => s != passkeys || !Platform.isAndroid);
}

typedef LibrarySelection = ({String id, bool isPasskey});

/// Project the unlocked accounts and device passkeys into a single library.
/// Only public labels participate in search. A linked passkey appears once
/// under All items and is always findable under Passkeys.
class Library._(
  final List<AccountEntry> entries,
  final List<Passkey> passkeys,
  final Set<String> linked,
  final Map<Section, int> counts,
) {
  int get length => entries.length + passkeys.length;

  LibrarySelection selectionAt(int index) => index < entries.length
      ? (id: entries[index].key, isPasskey: false)
      : (id: passkeys[index - entries.length].id, isPasskey: true);

  int selectedIndex(LibrarySelection? selection) {
    if (selection == null) return 0;
    final index = selection.isPasskey
        ? passkeys.indexWhere((key) => key.id == selection.id)
        : entries.indexWhere((entry) => entry.key == selection.id);
    if (index < 0) return 0;
    return selection.isPasskey ? entries.length + index : index;
  }

  factory filter(
    Iterable<AccountEntry> accounts,
    List<Passkey> keys, {
    required Section section,
    required String query,
    required bool sidebar,
  }) {
    final terms = query.isEmpty
        ? const <String>[]
        : query.toLowerCase().split(RegExp(r'\s+'));
    bool matches(String label) => terms.every(label.toLowerCase().contains);
    final counts = {for (final item in Section.values) item: 0};
    final entries = <AccountEntry>[];
    final passkeys = <Passkey>[];
    final linked = <String>{};
    final identities = keys.map((p) => p.identity).nonNulls.toSet();
    final linkedIdentities = <LoginIdentity>{};
    var total = 0;
    for (final entry in accounts) {
      final item = entry.value;
      total++;
      if (sidebar) {
        for (final group in const [
          Section.favorites,
          Section.passwords,
          Section.codes,
          Section.recovery,
        ]) {
          if (group.includes(item)) counts[group] = counts[group]! + 1;
        }
      }
      if (identities.isNotEmpty) {
        final identity = item.identity;
        if (identity != null && identities.contains(identity)) {
          linked.add(entry.key);
          linkedIdentities.add(identity);
        }
      }
      if (section.includes(item) &&
          (terms.isEmpty ||
              matches(
                '${item.title} ${item.subtitle ?? ''} ${item.website}',
              ))) {
        entries.add(entry);
      }
    }
    counts[Section.passkeys] = keys.length;
    for (final key in keys) {
      final standalone = !linkedIdentities.contains(key.identity);
      if (standalone) total++;
      if ((section == .passkeys || section == .all && standalone) &&
          (terms.isEmpty || matches('${key.domain} ${key.username}'))) {
        passkeys.add(key);
      }
    }
    counts[Section.all] = total;
    return Library._(entries, passkeys, linked, counts);
  }
}
