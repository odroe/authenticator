import 'dart:convert';

import 'package:hotp/hotp.dart';

import '../entities/account.dart';

/// Stored inside SQLCipher. The Apple credential provider reads this same shape.
/// Counter strings preserve the full signed 64-bit range across JSON readers.
String encodeAccount(Account account) {
  final otp = account.otp;
  return jsonEncode({
    'v': 1,
    'issuer': account.issuer,
    'name': account.name,
    'website': account.website,
    'password': account.password,
    'notes': account.notes,
    'recoveryCodes': account.recoveryCodes,
    'favorite': account.favorite,
    if (otp != null)
      'otp': {
        'type': otp.type.name,
        'secret': otp.secret,
        'algorithm': otp.algorithm.name,
        'format': otp.format.name,
        'digits': otp.digits,
        'period': otp.period,
        'counter': otp.counter?.toString(),
      },
  });
}

Account decodeAccount(String text) {
  try {
    final data = jsonDecode(text) as Map<String, dynamic>;
    if (data['v'] != 1) throw const FormatException();
    final otp = data['otp'] as Map<String, dynamic>?;
    return Account(
      issuer: data['issuer'] as String,
      name: data['name'] as String?,
      website: data['website'] as String,
      password: data['password'] as String,
      notes: data['notes'] as String,
      recoveryCodes: (data['recoveryCodes'] as List).cast<String>(),
      favorite: data['favorite'] as bool,
      otp: otp == null
          ? null
          : Otp(
              type: AccountType.values.byName(otp['type'] as String),
              secret: otp['secret'] as String,
              algorithm: Algorithm.values.byName(otp['algorithm'] as String),
              format: OtpFormat.values.byName(otp['format'] as String),
              digits: otp['digits'] as int,
              period: otp['period'] as int,
              counter: otp['counter'] == null
                  ? null
                  : int.parse(otp['counter'] as String),
            ),
    );
  } catch (_) {
    throw const FormatException('Unsupported or damaged account.');
  }
}
