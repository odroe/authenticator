import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../test/support.dart';

/// Run with flutter test tool/verify_apple.dart after a debug macOS build.
/// Link the provider's actual CocoaPod, not the Flutter native asset.
void main() {
  test('the Apple provider opens a Dart vault and reproduces public protocol vectors', () async {
    final directory = await Directory.systemTemp.createTemp(
      'auth-apple-protocol-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final vault = filesFor(directory);
    final store = await vault.open(testKey);
    try {
      final account = fixtureAccount('Example', name: 'mira', digits: 8)
          .copyWith(
            website: 'https://example.invalid/login',
            password: 'synthetic',
          );
      store.insertNewBatch({
        'expected': account,
        'subdomain': account.copyWith(
          website: 'https://sub.example.invalid',
          name: 'another',
        ),
        'similar': account.copyWith(
          website: 'https://another-example.invalid',
          name: 'another-2',
        ),
        'insecure': account.copyWith(
          website: 'http://example.invalid',
          name: 'http',
        ),
        'userinfo': account.copyWith(
          website: 'https://other.invalid@example.invalid',
          name: 'userinfo',
        ),
        'labelOnly': account.copyWith(
          website: '',
          issuer: 'example.invalid',
          name: 'another-3',
        ),
      });
    } finally {
      store.close();
    }
    final program = '${directory.path}/verify';
    final build = await Process.run('xcrun', [
      'swiftc',
      '-F',
      'build/macos/Build/Products/Debug/SQLCipher',
      '-framework',
      'SQLCipher',
      '-framework',
      'Security',
      'apple/SharedVault.swift',
      'apple/CloudVault.swift',
      'apple/Provider/ReadVault.swift',
      'apple/Provider/WebAuthn.swift',
      'apple/Tests/ProtocolChecks.swift',
      '-o',
      program,
    ]);
    expect(build.exitCode, 0, reason: build.stderr as String);
    final result = await Process.run(program, [vault.database.path]);
    expect(result.exitCode, 0, reason: result.stderr as String);
    print(result.stdout);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
