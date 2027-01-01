import 'dart:io';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final card = buildStarterCatalog().byId.values.first;
  final number = card.printedId;
  final file = Uint8List.fromList([0xFF, 0xD8, 1]);

  test('knows which cards have an own picture', () async {
    final store = MemoryCardPictureStore();
    final pictures = CardPictures(store, files: FakePictureFiles());
    addTearDown(pictures.dispose);
    var changes = 0;
    pictures.addListener(() => changes++);
    expect(pictures.imageOf(number), isNull);
    expect(await pictures.add(number, file), AddedPicture.added);
    expect(pictures.imageOf(number), isNotNull);
    expect(pictures.numbers, [number]);
    expect(changes, 1);
    await pictures.refresh();
    expect(changes, 1);
    await pictures.remove(number);
    expect(pictures.imageOf(number), isNull);
    expect(store.pictures, isEmpty);
    store.isFull = true;
    expect(await pictures.add(number, file), AddedPicture.noRoom);
  });

  test('keeps which pictures get the name and numbers', () async {
    final store = MemoryCardPictureStore();
    final storage = MemoryAppStorage();
    CardPictures open() {
      final pictures = CardPictures(
        store,
        files: FakePictureFiles(),
        storage: storage,
      );
      addTearDown(pictures.dispose);
      return pictures;
    }

    final pictures = open()..mark(number, isMarked: true);
    expect(pictures.isMarked(number), isFalse, reason: 'It has no picture.');
    await pictures.add(number, file);
    expect(pictures.isMarked(number), isTrue);
    storage.isFull = true;
    expect(pictures.mark(number, isMarked: false), isFalse);
    storage.isFull = false;
    expect(pictures.mark(number, isMarked: true), isTrue);
    final again = open();
    await again.refresh();
    expect(again.isMarked(number), isTrue);
    await again.remove(number);
    await again.add(number, file);
    expect(again.isMarked(number), isFalse, reason: 'It is another picture.');
    for (final damaged in ['{', '3', '[3]']) {
      storage.write('cardPictures.marked', damaged);
      final next = open();
      await next.refresh();
      expect(next.isMarked(number), isFalse);
    }
  });

  group('the folder', () {
    late Directory parent;
    late FolderCardPictureStore store;
    Set<String> names() => {
      for (final entry in store.folder.listSync()) entry.uri.pathSegments.last,
    };

    setUp(() {
      parent = Directory.systemTemp.createTempSync('cards');
      store = FolderCardPictureStore(Directory('${parent.path}/pictures'));
    });
    tearDown(() => parent.deleteSync(recursive: true));

    test('keeps a file with the number of the card', () async {
      expect(await store.list(), isEmpty);
      expect(await store.read('EX01-001'), isNull);
      expect(await store.write('EX01-001', file), isTrue);
      expect(names(), {'EX01-001.jpg'});
      expect(await store.read('EX01-001'), file);
      final before = await store.list();
      // Another kind of picture takes its place.
      expect(
        await store.write('EX01-001', Uint8List.fromList([0x89, 0x50])),
        isTrue,
      );
      expect(names(), {'EX01-001.png'});
      expect(await store.list(), isNot(before));
      expect(await store.read('EX01-001'), [0x89, 0x50]);
      await store.remove('EX01-001');
      expect(names(), isEmpty);
      expect(await store.read('EX01-001'), isNull);
    });

    test('has another version once a file has changed', () async {
      await store.write('EX01-001', file);
      final before = await store.list();
      expect(await store.list(), before);
      File('${store.folder.path}/EX01-001.jpg').writeAsBytesSync([...file, 2]);
      expect(await store.list(), isNot(before));
      expect(await store.read('EX01-001'), [...file, 2]);
    });

    test('never touches a file outside', () async {
      store.folder.createSync();
      final outside = File('${parent.path}/x.jpg')..writeAsBytesSync([1]);
      for (final number in ['../x', '${parent.path}/x', r'..\x', '', 'a b']) {
        expect(await store.write(number, file), isFalse, reason: number);
        expect(await store.read(number), isNull, reason: number);
        await store.remove(number);
      }
      expect(outside.readAsBytesSync(), [1]);
      expect(names(), isEmpty);
    });

    test('does not take an old list for a new one', () async {
      await store.write('EX01-001', file);
      final old = store.list();
      final png = Uint8List.fromList([0x89, 0x50]);
      await store.write('EX01-001', png);
      await old;
      expect(await store.read('EX01-001'), png);
    });

    test('writes over what was never finished', () async {
      store.folder.createSync();
      File('${store.folder.path}/EX01-001.new').writeAsBytesSync([1]);
      expect(await store.list(), isEmpty);
      await store.write('EX01-001', file);
      expect(names(), {'EX01-001.jpg'});
      expect(await store.read('EX01-001'), file);
    });

    test('takes two pictures for a card at once', () async {
      final results = await Future.wait([
        store.write('EX01-001', file),
        store.write('EX01-001', Uint8List.fromList([0x89, 0x50])),
      ]);
      expect(results, [true, true]);
      expect(names(), {'EX01-001.png'});
    });

    test('takes what the player puts there', () async {
      store.folder.createSync();
      for (final name in [
        'ex01-002.PNG',
        'EX01-003_p1.webp',
        'notes.txt',
        'my dog.png',
      ]) {
        File('${store.folder.path}/$name').writeAsBytesSync(file);
      }
      Directory('${store.folder.path}/EX01-009.png').createSync();
      expect((await store.list()).keys, {'EX01-002', 'EX01-003_P1'});
      expect(await store.read('EX01-002'), file);
      expect(await store.read('EX01-003_P1'), file);
    });

    test('that cannot be made keeps nothing', () async {
      File('${parent.path}/pictures').writeAsStringSync('in the way');
      expect(await store.write('EX01-001', file), isFalse);
      expect(await store.list(), isEmpty);
    });
  });
}
