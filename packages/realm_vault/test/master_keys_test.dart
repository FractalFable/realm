import 'dart:convert';

import 'package:realm_vault/realm_vault.dart';
import 'package:test/test.dart';

String _key(int first) => base64.encode([first, ...List.filled(31, 7)]);

void main() {
  test('reads one key as version 1', () {
    final keys = MasterKeys.parse(' ${_key(1)}\n');
    expect(keys.current, 1);
    expect(keys[1], [1, ...List.filled(31, 7)]);
    expect(keys[2], isNull);
  });

  test('the highest version encrypts, in any order', () {
    for (final setting in [
      '1:${_key(1)},10:${_key(2)},9:${_key(3)}',
      '10:${_key(2)}\n9:${_key(3)}\n1:${_key(1)}\n',
    ]) {
      final keys = MasterKeys.parse(setting);
      expect(keys.current, 10);
      expect(keys[1]!.first, 1);
      expect(keys[9]!.first, 3);
    }
  });

  test('reads the URL-safe alphabet and a key without padding', () {
    final bytes = [...List.filled(31, 0xfb), 0xff];
    final text = base64Url.encode(bytes).replaceAll('=', '');
    expect(MasterKeys.parse(text)[1], bytes);
  });

  test('refuses anything else, without quoting it', () {
    final good = _key(1);
    for (final setting in [
      '',
      ' , ',
      'correct horse battery staple',
      'correct-horse-battery-staple',
      base64.encode(List.filled(31, 7)..[0] = 1),
      base64.encode(List.filled(33, 7)..[0] = 1),
      base64.encode(List.filled(32, 0)),
      '$good,${_key(2)}',
      '0:$good',
      '-1:$good',
      '01:$good',
      '1234567890:$good',
      'a:$good',
      '1:$good,1:${_key(2)}',
      '1:$good,2:$good',
      '1:2:$good',
    ]) {
      expect(
        () => MasterKeys.parse(setting),
        throwsA(
          isA<FormatException>()
              .having((e) => e.source, 'source', isNull)
              .having((e) => e.message, 'message', isNot(contains(good)))
              .having((e) => e.message, 'message', isNot(contains('horse'))),
        ),
        reason: setting,
      );
    }
  });

  test('does not print the keys', () {
    expect('${MasterKeys.parse(_key(1))}', 'MasterKeys(versions: 1)');
  });
}
