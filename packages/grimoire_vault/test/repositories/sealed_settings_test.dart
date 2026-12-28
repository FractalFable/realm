import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_vault/grimoire_vault.dart';

void main() {
  late VaultKey key;
  late MemoryStorage storage;
  setUp(() async {
    key = (await VaultKey.create('moss-lantern-owl-river')).key;
    storage = MemoryStorage();
  });

  test('keeps a text that only the open vault can read', () async {
    final settings = SealedSettings(key, storage);
    expect(await settings.read('ai'), isNull);
    expect(await settings.write('ai', 'sk-secret č'), isTrue);
    expect(await settings.read('ai'), 'sk-secret č');
    expect(await SealedSettings(key, storage).read('ai'), 'sk-secret č');
    expect('${storage.texts}', isNot(contains('sk-secret')));

    final other = (await VaultKey.create('moss-lantern-owl-river')).key;
    expect(await SealedSettings(other, storage).read('ai'), isNull);

    settings.remove('ai');
    expect(storage.texts, isEmpty);
  });

  test('reads nothing that was moved, changed, or cut', () async {
    final settings = SealedSettings(key, storage);
    await settings.write('ai', 'sk-secret');
    final MapEntry(key: name, value: sealed) = storage.texts.entries.single;
    storage.texts['${name}2'] = sealed;
    expect(await settings.read('ai2'), isNull);
    for (final wrong in ['', 'x', sealed.substring(4), '$sealed.a', 'a.b']) {
      storage.texts[name] = wrong;
      expect(await settings.read('ai'), isNull, reason: wrong);
    }
  });

  test('a lock that comes first wins', () async {
    final settings = SealedSettings(key, storage);
    await settings.write('kept', 'sk-secret');
    final writing = settings.write('ai', 'sk-secret');
    final reading = settings.read('kept');
    settings.close(); // The key is still needed to save the last note.
    expect(await writing, isFalse);
    expect(await reading, isNull);
    expect(await settings.read('kept'), isNull);
    expect(storage.texts, hasLength(1));
    expect(await settings.write('ai', 'sk-secret'), isFalse);
    expect(await settings.read('ai'), isNull);
  });

  test('a slow write does not bring back what was removed', () async {
    final settings = SealedSettings(key, storage);
    final writing = settings.write('ai', 'sk-secret');
    settings.remove('ai');
    expect(await writing, isFalse);
    expect(storage.texts, isEmpty);
  });

  test('two settings can be written at once', () async {
    final settings = SealedSettings(key, storage);
    expect(await (settings.write('a', '1'), settings.write('b', '2')).wait, (
      true,
      true,
    ));
    expect(await settings.read('a'), '1');
  });

  test('says when there is no room', () async {
    storage.room = 10;
    expect(await SealedSettings(key, storage).write('ai', 'text'), isFalse);
  });

  test('what was on its way is not there after all were deleted', () async {
    final writing = SealedSettings(key, storage).write('ai', 'sk-secret');
    SealedSettings.forgetAll(storage);
    expect(await writing, isFalse);
    expect(storage.texts, isEmpty);
  });

  test('forgets those of every vault, and nothing else', () async {
    final other = (await VaultKey.create('moss-lantern-owl-river')).key;
    await SealedSettings(key, storage).write('ai', 'a');
    await SealedSettings(other, storage).write('ai', 'b');
    storage.write('grimoire.session', 'c');
    SealedSettings.forgetAll(storage);
    expect(storage.texts.keys, ['grimoire.session']);
  });
}
