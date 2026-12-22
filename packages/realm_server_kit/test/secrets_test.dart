import 'dart:io';

import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('secrets_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a secret file wins over the variable and is trimmed', () {
    final file = File('${dir.path}/url')..writeAsStringSync('from-file\n');
    expect(
      readSecret({'KEY': 'from-env', 'KEY_FILE': file.path}, 'KEY'),
      'from-file',
    );
  });

  test('uses the variable without a file, and null when nothing is set', () {
    expect(
      readSecret({'KEY': ' from-env ', 'KEY_FILE': ''}, 'KEY'),
      'from-env',
    );
    expect(readSecret({}, 'KEY'), isNull);
    expect(readSecret({'KEY': ' '}, 'KEY'), isNull);
  });

  test('a missing or empty file never falls back to the variable', () {
    final empty = File('${dir.path}/empty')..writeAsStringSync('\n');
    for (final path in ['${dir.path}/missing', empty.path]) {
      expect(
        () => readSecret({'KEY': 'from-env', 'KEY_FILE': path}, 'KEY'),
        throwsStateError,
      );
    }
  });
}
