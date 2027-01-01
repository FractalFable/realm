import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/src/look/card_picture_actions.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  setUpAll(loadRealmFonts);

  final card = buildStarterCatalog().byId.values.first;
  final number = card.printedId;
  final file = Uint8List.fromList([0xFF, 0xD8, 1]);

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
