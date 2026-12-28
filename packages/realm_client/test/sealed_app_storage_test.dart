@TestOn('windows')
library;

import 'dart:convert';

import 'package:realm_client/realm_client.dart';
import 'package:realm_client/src/sealed_app_storage.dart';
import 'package:test/test.dart';

void main() {
  test('keeps texts that cannot be read without Windows', () {
    final storage = MemoryAppStorage();
    SealedAppStorage open() => SealedAppStorage(storage);

    expect(open().read('note'), isNull);
    for (final text in ['', 'secret – ②', 'long' * 5000]) {
      expect(open().write('note', text), isTrue);
      expect(open().read('note'), text);
    }
    open().write('note', 'secret');
    final bytes = base64Decode(storage.texts['note']!);
    expect(latin1.decode(bytes), isNot(contains('secret')));

    storage.write('note', base64Encode(bytes..last ^= 1));
    expect(open().read('note'), isNull);
    storage.write('note', 'not sealed');
    expect(open().read('note'), isNull);
    open().remove('note');
    expect(storage.texts, isEmpty);
  });
}
