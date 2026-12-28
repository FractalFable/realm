import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/look/card_picture_actions.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  setUpAll(loadRealmFonts);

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

  group('the buttons', () {
    late MemoryCardPictureStore store;
    late FakePictureFiles files;
    late CardPictures pictures;

    Future<void> open(WidgetTester tester, Widget child) async {
      store = MemoryCardPictureStore();
      files = FakePictureFiles()
        ..picked = PictureFile(name: 'dog.png', bytes: file);
      pictures = CardPictures(store, files: files, nameOf: (_) => card.name);
      addTearDown(pictures.dispose);
      await tester.pumpWidget(
        CardPicturesScope(
          pictures: pictures,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example',
              primaryColorArgb: 0xFF1565C0,
            ),
            home: RealmPage(child: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String name) async {
      await tester.tap(_key(name));
      await tester.pumpAndSettle();
    }

    testWidgets('choose a picture and bring the original back', (tester) async {
      await open(tester, CardPictureActions(card: card));
      expect(_key('card_picture_original'), findsNothing);
      await tap(tester, 'card_picture_choose');
      await tap(tester, 'crop_cancel');
      expect(store.pictures, isEmpty);
      await tap(tester, 'card_picture_choose');
      await tap(tester, 'crop_done');
      expect(store.pictures.keys, [number]);
      expect(find.text('Change my picture'), findsOneWidget);
      expect(pictures.isMarked(number), isFalse);
      await tap(tester, 'card_picture_marked');
      expect(pictures.isMarked(number), isTrue);

      files.picked = PictureFile(
        name: 'cat.png',
        bytes: await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), .src);
          final image = await recorder.endRecording().toImage(63, 88);
          final png = (await image.toByteData(format: .png))!;
          return Uint8List.sublistView(png);
        }),
      );
      await tap(tester, 'card_picture_choose');
      // Pictures are decoded outside of the time of the test.
      final warning = find.textContaining('replaces and deletes');
      for (var i = 0; i < 100 && warning.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(warning, findsOneWidget);
      await tap(tester, 'crop_cancel');

      await tap(tester, 'card_picture_original');
      expect(find.textContaining(card.nameWithId), findsOneWidget);
      await tap(tester, 'card_picture_keep');
      expect(store.pictures, isNotEmpty);
      await tap(tester, 'card_picture_original');
      await tap(tester, 'card_picture_delete');
      expect(store.pictures, isEmpty);
      expect(_key('card_picture_original'), findsNothing);
    });

    testWidgets('say what is wrong', (tester) async {
      await open(tester, CardPictureActions(card: card));
      files.isReadable = false;
      await tap(tester, 'card_picture_choose');
      await tap(tester, 'crop_done');
      expect(find.textContaining('"dog.png" is not a picture'), findsOneWidget);
      files.isReadable = true;
      store.isFull = true;
      await tap(tester, 'card_picture_choose');
      await tap(tester, 'crop_done');
      expect(find.textContaining('no room'), findsOneWidget);
    });

    testWidgets('list all of them', (tester) async {
      await open(tester, const OwnCardPicturesList());
      expect(_key('card_picture_all'), findsNothing);
      await pictures.add(number, file);
      await pictures.add('EX01-999', file);
      await tester.pumpAndSettle();
      expect(find.text(card.nameWithId), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tap(tester, 'card_picture_$number');
      await tap(tester, 'card_picture_delete');
      expect(store.pictures.keys, ['EX01-999']);
      await pictures.add(number, file);
      await tester.pumpAndSettle();
      await tap(tester, 'card_picture_all');
      await tap(tester, 'card_picture_delete');
      expect(store.pictures, isEmpty);
    });
  });
}
