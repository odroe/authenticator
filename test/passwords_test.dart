import 'package:authenticator/entities/passwords.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'generated passwords honor length, exclusions and each chosen alphabet',
    () {
      final value = generatePassword(24, Alphabet.values.toSet());
      expect(value.length, 24);
      expect(value, isNot(matches(RegExp('[O0Il1]'))));
      for (final group in Alphabet.values) {
        expect(group.characters.split('').any(value.contains), isTrue);
      }
      expect(generatePassword(12, {.digits}), matches(RegExp(r'^[2-9]{12}$')));
    },
  );

  test('reports specific issues for both sides of a reuse and skips empty credentials', () {
    final findings = reviewPasswords({
      'a': 'synthetic-test',
      'b': 'synthetic-test',
      'c': '',
      'd': 'xxxxxxxxxxxx',
      'e': 'short',
    });
    expect(findings, {
      'a': {PasswordFinding.reused},
      'b': {PasswordFinding.reused},
      'd': {PasswordFinding.repeated},
      'e': {PasswordFinding.short},
    });
  });
}
