import 'package:realm_client/realm_client.dart';
import 'package:test/test.dart';

void main() {
  test('keeps, replaces, and forgets a text', () {
    final storage = openAppStorage('test');
    expect(storage.read('note'), isNull);
    expect(storage.write('note', 'one'), isTrue);
    expect(storage.write('note', 'two'), isTrue);
    expect(storage.read('note'), 'two');
    storage.remove('note');
    expect(storage.read('note'), isNull);
  });

  test('keeps the old text when there is no room for the new one', () {
    final storage = MemoryAppStorage()
      ..write('note', 'old')
      ..isFull = true;
    expect(storage.write('note', 'new'), isFalse);
    expect(storage.read('note'), 'old');
  });

  test('keeps long texts, too', () async {
    final storage = MemoryAppStorage();
    final texts = openLongTexts('test', storage);
    expect(await texts.read('book'), isNull);
    expect(await texts.write('book', 'one'), isTrue);
    storage.isFull = true;
    expect(await texts.write('book', 'two'), isFalse);
    expect(await texts.read('book'), 'one');
    await texts.remove('book');
    expect(await texts.read('book'), isNull);
  });
}
