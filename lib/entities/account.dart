import 'package:flutter/foundation.dart' show listEquals;
import 'package:hotp/hotp.dart';

typedef LoginIdentity = ({String domain, String username});

Uri? loginWebsite(String value) {
  if (value.isEmpty || value.contains(RegExp(r'[\s\\]'))) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return uri;
}

enum OtpFormat() {
  decimal,
  steam,
}

// Indexes are persisted by the original Hive and SQLite formats.
enum AccountType() {
  HOTP,
  TOTP,
}

class const Otp({
  required final String secret,
  final AccountType type = .TOTP,
  final Algorithm algorithm = .sha1,
  final OtpFormat format = .decimal,
  final int digits = 6,
  final int period = 30,
  final int? counter,
}) {
  String get kind => format == .steam ? 'Steam Guard' : type.name;

  Otp next() {
    if (type != .HOTP || counter == null || counter! >= Hotp.maxCounter) {
      throw StateError('Counter cannot be advanced.');
    }
    return Otp(
      secret: secret,
      type: type,
      algorithm: algorithm,
      format: format,
      digits: digits,
      period: period,
      counter: counter! + 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Otp &&
      type == other.type &&
      algorithm == other.algorithm &&
      format == other.format &&
      digits == other.digits &&
      period == other.period &&
      counter == other.counter &&
      secret == other.secret;

  @override
  int get hashCode =>
      Object.hash(type, algorithm, format, digits, period, counter, secret);
}

/// Immutable so a confirmation always refers to the value the user reviewed.
/// Passkey private keys never enter the Dart account model.
class Account({
  required final String issuer,
  final String? name,
  final String website = '',
  final String password = '',
  final String notes = '',
  final Otp? otp,
  final bool favorite = false,
  Iterable<String> recoveryCodes = const [],
}) {
  final List<String> recoveryCodes = List.unmodifiable(recoveryCodes);

  (String, String) get labels => (issuer, name ?? '');
  String get title => issuer.isEmpty ? name ?? '' : issuer;
  String? get subtitle => issuer.isEmpty || (name ?? '').isEmpty ? null : name;
  String get label => [title, ?subtitle].join(' · ');

  LoginIdentity? get identity {
    final user = name;
    if (user == null || user.isEmpty) return null;
    final site = loginWebsite(website);
    return site == null ? null : (domain: site.host, username: user);
  }

  Account copyWith({
    String? issuer,
    String? name,
    String? website,
    String? password,
    String? notes,
    bool? favorite,
    Iterable<String>? recoveryCodes,
  }) => Account(
    issuer: issuer ?? this.issuer,
    name: name == '' ? null : name ?? this.name,
    website: website ?? this.website,
    password: password ?? this.password,
    notes: notes ?? this.notes,
    otp: otp,
    favorite: favorite ?? this.favorite,
    recoveryCodes: recoveryCodes ?? this.recoveryCodes,
  );

  /// Setup and removal are separate from editing a login's labels.
  Account withOtp(Otp? value) => Account(
    issuer: issuer,
    name: name,
    website: website,
    password: password,
    notes: notes,
    otp: value,
    favorite: favorite,
    recoveryCodes: recoveryCodes,
  );

  @override
  bool operator ==(Object other) =>
      other is Account &&
      issuer == other.issuer &&
      name == other.name &&
      website == other.website &&
      password == other.password &&
      notes == other.notes &&
      favorite == other.favorite &&
      otp == other.otp &&
      listEquals(recoveryCodes, other.recoveryCodes);

  @override
  int get hashCode => Object.hash(
    issuer,
    name,
    website,
    password,
    notes,
    favorite,
    otp,
    Object.hashAll(recoveryCodes),
  );
}
