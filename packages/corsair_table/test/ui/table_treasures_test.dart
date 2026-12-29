import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final catalog = buildStarterCatalog();
  final fighting = [
    for (final treasure in VoyageEngine(catalog).content.treasures)
      if (treasure.helpsInFights) treasure,
  ];
  final quill = fighting.firstWhere((treasure) => treasure.id == 'quill');
  final compass = fighting.firstWhere((treasure) => treasure.id == 'compass');

  // The font of tests is twice as wide as ours, so nothing would fit.
  setUpAll(() async {
    final loader = FontLoader(RealmTexts.sans);
    for (final file in Directory('../realm_ui/fonts').listSync()) {
      if (file is File && file.path.contains('Sans')) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      }
    }
    await loader.load();
  });

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    List<Treasure> own = const [],
    List<Treasure> theirs = const [],
    Brightness brightness = .light,
    double textScale = 1,
  }) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
      difficulty: .novice,
      seed: 3,
      playerHandle: 'Alpha',
      botHandle: 'Beta',
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: brightness == .light ? 0xFF6B2D5C : 0xFF2D6B5C,
        ),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(
            onBack: () {},
            treasures: {.p1: own, .p2: theirs},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final brightness in Brightness.values) {
    testWidgets('a monitor says what the opponent has, in $brightness', (
      tester,
    ) async {
      await pump(
        tester,
        const Size(1920, 1032),
        own: [compass],
        theirs: [quill],
        brightness: brightness,
      );
      expect(find.textContaining(quill.text), findsOneWidget);
      expect(find.text('1 treasure'), findsOneWidget);
      await tester.tap(_key('corsair_treasures_p1'));
      await tester.pumpAndSettle();
      final dialog = _key('corsair_treasures_dialog');
      for (final text in ['Beta', quill.text, 'Alpha', compass.text]) {
        expect(
          find.descendant(of: dialog, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      await tester.tap(_key('corsair_treasures_close'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    });
  }

  for (final size in const [
    Size(1920, 945),
    Size(1366, 650),
    Size(1280, 720),
  ]) {
    testWidgets('they leave the button and the cards free at $size', (
      tester,
    ) async {
      for (final theirs in [
        [quill],
        fighting.take(2).toList(),
        fighting,
      ]) {
        await pump(tester, size, own: [compass], theirs: theirs);
        final list = tester.getRect(_key('corsair_treasures_p2'));
        expect(_key('corsair_treasures_p2').hitTestable(), findsOneWidget);
        expect(
          list.overlaps(tester.getRect(_key('corsair_end_turn'))),
          isFalse,
        );
        // Neither do the icons reach it, nor the list the icons.
        final icons = tester.getRect(_key('corsair_table_menu'));
        expect(
          icons.bottom,
          lessThan(tester.getRect(_key('corsair_end_turn')).top),
        );
        expect(list.overlaps(icons), isFalse);
        for (final tile in find.byType(BoardCardTile).evaluate()) {
          final card = tester.getRect(find.byWidget(tile.widget));
          expect(card.overlaps(list), isFalse);
        }
      }
    });
  }

  testWidgets('what does not fit is counted, and a tap shows it', (
    tester,
  ) async {
    await pump(tester, const Size(1920, 1080), theirs: fighting);
    expect(find.textContaining(RegExp(r'^\+ \d+ more$')), findsOneWidget);
    await tester.tap(_key('corsair_treasures_p2'));
    await tester.pumpAndSettle();
    expect(find.text(fighting.last.text), findsOneWidget);
  });

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('a phone has them in the menu at $size', (tester) async {
      await pump(tester, size, theirs: [quill]);
      expect(_key('corsair_treasures_p2'), findsNothing);
      await tester.tap(_key('corsair_table_menu'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_treasures'));
      await tester.pumpAndSettle();
      expect(find.text(quill.text), findsOneWidget);
      // Nothing is said about a player who has none.
      expect(
        find.descendant(
          of: _key('corsair_treasures_dialog'),
          matching: find.text('Alpha'),
        ),
        findsNothing,
      );
    });
  }

  for (final size in const [Size(390, 844), Size(1920, 1032)]) {
    testWidgets('a match without treasures does not mention them at $size', (
      tester,
    ) async {
      await pump(tester, size);
      expect(find.textContaining('treasure'), findsNothing);
      await tester.tap(_key('corsair_table_menu'));
      await tester.pumpAndSettle();
      expect(find.text('Treasures'), findsNothing);
    });
  }

  for (final (size, textScale) in const [
    (Size(1024, 640), 1.0),
    (Size(1366, 650), 1.0),
    (Size(1280, 800), 1.0),
    (Size(1280, 800), 2.0),
    (Size(1920, 1032), 1.0),
    (Size(1920, 1032), 2.0),
  ]) {
    testWidgets('the most of them leave room at $size, text x$textScale', (
      tester,
    ) async {
      await pump(
        tester,
        size,
        own: fighting,
        theirs: fighting,
        textScale: textScale,
      );
      for (final key in ['corsair_treasures_p2', 'corsair_keep_hand']) {
        await tester.ensureVisible(_key(key));
        await tester.pumpAndSettle();
        expect(_key(key).hitTestable(), findsOneWidget, reason: key);
      }
      await tester.tap(_key('corsair_keep_hand'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_key('corsair_treasures_p1'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_treasures_p1'));
      await tester.pumpAndSettle();
      expect(_key('corsair_treasures_dialog'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
