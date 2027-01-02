import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_scan/src/reading/start_scan.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'scan_fakes.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final [a, b, c, d, ...] = catalog.manifest.cards;

  setUpAll(loadRealmFonts);

  late FakeMarketScans scans;
  late MarketCubit cubit;
  late List<Uint8List> files;

  Finder key(String name) => find.byKey(ValueKey('corsair_market_$name'));

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 1600),
    Brightness brightness = .light,
    int seed = 0xFF0E6BA8,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    scans = FakeMarketScans();
    cubit = MarketCubit(startScan: scans.start);
    addTearDown(cubit.close);
    files = [
      for (var i = 0; i < 4; i++)
        (await tester.runAsync(() => pictureFile(200 + i, 60)))!,
    ];
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: MarketScreen(
              catalog: catalog,
              pick: () async => (bytes: files.removeAt(0)),
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> add(WidgetTester tester, MarketPage? page) async {
    final count = scans.started.length;
    await tester.ensureVisible(key('pick'));
    await tester.tap(key('pick'));
    for (var i = 0; i < 200 && scans.started.length == count; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(find.text('Reading 1 screenshot...'), findsOneWidget);
    scans.started.last.answer.complete(page);
    await tester.pumpAndSettle();
  }

  final order = marketPage(.order, [
    marketRow(a.id, 4, cents: 25),
    marketRow(b.id, 3, cents: 100),
  ]);
  final list = marketPage(.wants, [
    marketRow(a.id, 4),
    marketRow(b.id, 4),
    marketRow(c.id, 2),
  ]);

  String textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data!;

  testWidgets('says what to delete and what to lower', (tester) async {
    await open(tester);
    await add(tester, list);
    expect(find.textContaining('Now add screenshots of what'), findsOneWidget);
    await add(tester, order);
    expect(key('hint'), findsNothing);
    expect(textOf(tester, 'list_0_total'), '3 of 10 cards still to buy');
    expect(textOf(tester, 'order_0_total'), '7 cards, 4.00 €');
    expect(find.text('Delete (1)'), findsOneWidget);
    expect(find.text('Lower the Number (1)'), findsOneWidget);
    expect(find.text('4 → 1'), findsOneWidget);
    expect(find.text(a.nameWithId), findsOneWidget);
    expect(find.text(c.nameWithId), findsNothing);
    expect(key('list_0_sure'), findsOneWidget);
    await tap(tester, 'list_0_more');
    expect(find.text(c.nameWithId), findsOneWidget);
  });

  /// What the player has copied.
  String? Function() listenToClipboard(WidgetTester tester) {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return () => copied;
  }

  testWidgets('copies what is left for a new list', (tester) async {
    final copied = listenToClipboard(tester);
    await open(tester);
    await add(tester, list);
    await add(tester, order);
    await tap(tester, 'list_0_copy');
    expect(copied(), '1 ${b.name} ${b.id}\n2 ${c.name} ${c.id}');
  });

  testWidgets('says what the copied text lacks', (tester) async {
    listenToClipboard(tester);
    await open(tester);
    await add(
      tester,
      marketPage(.wants, [
        marketRow(b.id, 1, version: 2),
        marketRow(c.id, 0, doubts: {.copies}),
        marketRow(null, 2, doubts: {.card}),
      ]),
    );
    expect(find.text('3 of 3 cards still to buy'), findsOneWidget);
    await tap(tester, 'list_0_copy');
    expect(find.textContaining('choose the versions'), findsOneWidget);
    expect(find.textContaining('unknown cards are not in it'), findsOneWidget);
    expect(
      find.textContaining('cards without a number are not in it'),
      findsOneWidget,
    );
  });

  testWidgets('copies nothing of a list with only unknown cards', (
    tester,
  ) async {
    await open(tester);
    await add(
      tester,
      marketPage(.wants, [
        marketRow(null, 2, doubts: {.card}),
      ]),
    );
    expect(find.text('2 of 2 cards still to buy'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('corsair_market_list_0_copy')),
      findsNothing,
    );
  });

  testWidgets('lets the player correct what was hard to read', (tester) async {
    await open(tester);
    await add(tester, order);
    await add(
      tester,
      marketPage(.wants, [
        marketRow(null, 2, doubts: {.card}),
        marketRow(b.id, 0, doubts: {.copies}),
      ], stated: 6),
    );
    expect(find.text('Please Check (2)'), findsOneWidget);
    expect(find.text('Unknown card'), findsWidgets);
    expect(find.textContaining('so 4 are missing'), findsOneWidget);

    await tap(tester, 'list_0_please_1_0_edit');
    expect(find.text('Your Screenshot'), findsOneWidget);
    expect(tester.widget<RealmButton>(key('row_save')).onPressed, isNull);
    await tap(tester, 'row_choose');
    await tester.enterText(
      find.byKey(const ValueKey('corsair_scan_chooser_search')),
      a.id,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('corsair_scan_choose_${a.id}')));
    await tester.pumpAndSettle();
    await tap(tester, 'row_save');

    await tap(tester, 'list_0_please_1_1_edit');
    for (var i = 0; i < 4; i++) {
      await tap(tester, 'row_copies_more');
    }
    await tap(tester, 'row_save');
    expect(find.textContaining('Please Check'), findsNothing);
    expect(key('list_0_sure'), findsOneWidget);
    expect(find.text('4 → 1'), findsOneWidget);
  });

  testWidgets('adds a card that is missing, and removes one', (tester) async {
    await open(tester);
    await add(tester, order);
    await tap(tester, 'order_0_add');
    await tap(tester, 'row_choose');
    await tester.enterText(
      find.byKey(const ValueKey('corsair_scan_chooser_search')),
      d.id,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('corsair_scan_choose_${d.id}')));
    await tester.pumpAndSettle();
    await tap(tester, 'row_save');
    expect(textOf(tester, 'order_0_total'), '8 cards, 4.00 €');
    expect(find.textContaining('so 1 is too many'), findsOneWidget);
    await tap(tester, 'order_0_more');
    await tap(tester, 'order_0_ordered_0_2_edit');
    await tap(tester, 'row_remove');
    expect(textOf(tester, 'order_0_total'), '7 cards, 4.00 €');
  });

  testWidgets('two lists can share their cards or change places', (
    tester,
  ) async {
    await open(tester);
    await add(tester, list);
    expect(key('shared'), findsNothing);
    await add(tester, marketPage(.wants, [marketRow(a.id, 4)]));
    await add(tester, order);
    expect(textOf(tester, 'list_1_total'), '4 of 4 cards still to buy');
    await tap(tester, 'shared');
    expect(textOf(tester, 'list_1_total'), '0 of 4 cards still to buy');
    await tap(tester, 'own');
    await tap(tester, 'list_1_up');
    expect(textOf(tester, 'list_0_total'), '0 of 4 cards still to buy');
    expect(textOf(tester, 'list_1_total'), '7 of 10 cards still to buy');
  });

  testWidgets('says which screenshot is of no use, and starts over', (
    tester,
  ) async {
    await open(tester);
    await add(tester, null);
    final id = cubit.state.shots.single.id;
    expect(find.textContaining('No order and no wants list'), findsOneWidget);
    await tap(tester, 'failed_close_$id');
    expect(find.textContaining('No order and no wants list'), findsNothing);
    await add(tester, order);
    await tap(tester, 'clear');
    await tap(tester, 'clear_cancel');
    expect(key('order_0_total'), findsOneWidget);
    await tap(tester, 'clear');
    await tap(tester, 'clear_confirm');
    expect(cubit.state.shots, isEmpty);
  });

  testWidgets('a picture that goes away does not break an open row', (
    tester,
  ) async {
    await open(tester);
    await add(
      tester,
      marketPage(.wants, [
        marketRow(a.id, 2, doubts: {.copies}),
      ]),
    );
    await tap(tester, 'list_0_please_0_0_edit');
    cubit.clear();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap(tester, 'row_save');
    expect(cubit.state.shots, isEmpty);
  });

  for (final (name, size, brightness, seed, scale) in const [
    ('a phone', Size(390, 844), Brightness.light, 0xFF0E6BA8, 1.0),
    ('a phone in the dark', Size(390, 844), Brightness.dark, 0xFFB3261E, 1.0),
    ('a small phone', Size(320, 568), Brightness.light, 0xFFB3261E, 1.0),
    ('a sideways phone', Size(844, 390), Brightness.dark, 0xFF0E6BA8, 2.0),
    ('a desktop', Size(1920, 1600), Brightness.light, 0xFFB3261E, 1.0),
    ('a dark desktop', Size(1280, 1600), Brightness.dark, 0xFF0E6BA8, 1.0),
  ]) {
    testWidgets('everything can be reached on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
        textScale: scale,
      );
      await add(tester, list);
      await add(
        tester,
        marketPage(.wants, [
          marketRow(a.id, 2, version: 2, doubts: {.copies, .version}),
        ], stated: 5),
      );
      await add(tester, order);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      if (size.height >= 1600) {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tap(tester, 'list_1_please_1_0_edit');
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('reads a wants list for real', (tester) async {
    final rows = [(a, 4), (b, 3), (c, 12)];
    final page = await tester.runAsync(() async {
      final file = await pictureFile(900, 200, (canvas) {
        void write(String text, double x, double y) {
          TextPainter(
              text: TextSpan(
                text: text,
                style: const TextStyle(
                  fontFamily: RealmTexts.sans,
                  fontSize: 17,
                  color: Color(0xFF202020),
                ),
              ),
              textDirection: .ltr,
            )
            ..layout()
            ..paint(canvas, Offset(x, y));
        }

        write('3 Wants - 19 Cards', 20, 10);
        for (final (i, (card, count)) in rows.indexed) {
          write('$count', 60, 50.0 + i * 40);
          write('${card.name} (${card.id})', 140, 50.0 + i * 40);
        }
      });
      final codec = await ui.instantiateImageCodec(file);
      final image = (await codec.getNextFrame()).image;
      final pixels = await image.toByteData(format: .rawStraightRgba);
      return await startMarketScan(
        ScanJob(
          width: image.width,
          height: image.height,
          rgba: Uint8List.sublistView(pixels!),
          cards: ScanJob.cardsAsText(catalog),
          deckSize: null,
          prints: null,
          isMarket: true,
        ),
      ).page;
    });
    expect((page!.statedRows, page.statedCopies), (3, 19));
    expect(
      [for (final row in page.rows) (row.cardId, row.copies)],
      [for (final (card, count) in rows) (card.id, count)],
    );
  });
}
