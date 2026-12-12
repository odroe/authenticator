import 'dart:math';

enum Alphabet(final String characters) {
  lower('abcdefghijklmnopqrstuvwxyz'),
  upper('ABCDEFGHIJKLMNOPQRSTUVWXYZ'),
  digits('0123456789'),
  symbols('!@#\$%&*+-=?_.'),
}

String generatePassword(
  int length,
  Set<Alphabet> groups, {
  bool avoidAmbiguous = true,
}) {
  if (groups.isEmpty || length < groups.length)
    throw ArgumentError('Invalid password options.');
  final random = Random.secure();
  final source = groups.map((group) => group.characters).join();
  final alphabet = avoidAmbiguous
      ? source.replaceAll(RegExp('[O0Il1]'), '')
      : source;
  // Rejection sampling keeps every valid combination equally likely.
  while (true) {
    final password = List.generate(
      length,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    if (groups.every(
      (group) => group.characters.split('').any(password.contains),
    ))
      return password;
  }
}

/// Local checks are deliberately specific. No remote breach lookup or score.
enum PasswordFinding() {
  short,
  repeated,
  reused,
}

Map<String, Set<PasswordFinding>> reviewPasswords(
  Map<String, String> passwords,
) {
  final counts = <String, int>{};
  for (final value in passwords.values.where(
    (password) => password.isNotEmpty,
  )) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  final findings = <String, Set<PasswordFinding>>{};
  for (final MapEntry(:key, :value) in passwords.entries) {
    if (value.isEmpty) continue;
    final problems = <PasswordFinding>{
      if (value.runes.length < 12) .short,
      if (value.runes.toSet().length == 1) .repeated,
      if (counts[value]! > 1) .reused,
    };
    if (problems.isNotEmpty) findings[key] = problems;
  }
  return findings;
}
