import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_scan/src/reading/start_scan.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'scan_fakes.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final deck = catalog.starterDecks.first.deck;
  final leaderId = deck.leaderId;
  final [first, second, third, ...] = deck.mainDeck;

  setUpAll(loadRealmFonts);

  late FakeScans scans;
  late Uint8List file;
  DeckList? result;
  var isClosed = false;

  Finder key(String name) => find.byKey(ValueKey('corsair_scan_$name'));

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF0E6BA8,
    double textScale = 1,
    PickPicture? pick,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    scans = FakeScans();
    result = null;
    isClosed = false;
    file = (await tester.runAsync(
      () => pictureFile(200, 150, (canvas) {
        canvas.drawRect(
          const Rect.fromLTWH(4, 4, 20, 28),
          Paint()..color = const Color(0xFF884422),
        );
      }),
    ))!;
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  result = await showDeckScanDialog(
                    context,
                    catalog: catalog,
                    prints: FakeCardPrints(),
                    pick: pick ?? () async => (bytes: file),
                    startScan: scans.start,
                  );
                  isClosed = true;
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
  }

  /// Lets the picture open, which happens outside of the time of the test.
  Future<void> waitForScan(WidgetTester tester, {int count = 1}) async {
    for (var i = 0; i < 200 && scans.started.length < count; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(scans.started, hasLength(count));
  }

  Future<void> read(WidgetTester tester, List<ReadCard> cards) async {
    await tester.tap(key('pick'));
    await waitForScan(tester);
    expect(find.text('Looking for cards...'), findsOneWidget);
    scans.started.single.answer.complete(cards);
    await tester.pumpAndSettle();
  }

  testWidgets('says that the Leader is missing', (tester) async {
    await open(tester);
    await read(tester, [readCard(first.cardId)]);
    expect(
      find.text('No Leader was found. Please choose one.'),
      findsOneWidget,
    );
    expect(key('choose_leader'), findsOneWidget);
  });

  final cards = [
    readCard(leaderId, copies: 1),
    readCard(first.cardId),
    readCard(
      second.cardId,
      copies: 2,
      isCardSure: false,
      others: [third.cardId],
      area: const Area(30, 4, 20, 28),
    ),
  ];

  testWidgets('shows the deck, lets the player fix it, and returns it', (
    tester,
  ) async {
    await open(tester);
    await read(tester, cards);
    expect(find.text('We Found 6/50 Cards'), findsOneWidget);
    expect(
      find.text(
        'We are not sure about one card. Please compare it with yours.',
      ),
      findsOneWidget,
    );
    expect(find.text('Same card?'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Yours')).dx,
      lessThan(tester.getCenter(find.text('Our guess')).dx),
    );

    await tester.tap(key('change_0'));
    await tester.pumpAndSettle();
    await tester.tap(key('choose_${third.cardId}'));
    await tester.pumpAndSettle();
    expect(find.text('Same card?'), findsNothing);

    await tester.tap(key('more_0'));
    await tester.pump();
    await tester.tap(key('less_1'));
    await tester.pumpAndSettle();
    expect(find.text('We Found 6/50 Cards'), findsOneWidget);

    await tester.tap(key('use'));
    await tester.pumpAndSettle();
    expect(result!.leaderId, leaderId);
    expect(
      {for (final entry in result!.mainDeck) entry.cardId: entry.count},
      {third.cardId: 3, first.cardId: 3},
    );
  });

  testWidgets('a tap says that the guess is right', (tester) async {
    await open(tester);
    await read(tester, cards);
    expect(find.text('Yes, the Same'), findsOneWidget);
    await tester.tap(key('confirm_0'));
    await tester.pumpAndSettle();
    expect(find.text('Same card?'), findsNothing);
    expect(find.text('Our guess'), findsNothing);
    expect(key('change_0'), findsOneWidget);
  });

  testWidgets('says what to do with too many cards', (tester) async {
    await open(tester);
    await read(tester, [
      readCard(leaderId, copies: 1),
      readCard(first.cardId, copies: 51),
    ]);
    expect(
      find.text(
        'These are too many cards. Remove what is not in your picture.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('finds any card for one that is missing, but no Leader', (
    tester,
  ) async {
    await open(tester);
    await read(tester, cards);
    await tester.ensureVisible(key('add'));
    await tester.tap(key('add'));
    await tester.pumpAndSettle();
    Future<void> search(String text) async {
      await tester.enterText(key('chooser_search'), text);
      await tester.pumpAndSettle();
    }

    await search(leaderId);
    expect(find.text('No card has this name or number.'), findsOneWidget);
    await search(third.cardId.toLowerCase());
    await tester.tap(key('choose_${third.cardId}'));
    await tester.pumpAndSettle();
    expect(find.text('We Found 7/50 Cards'), findsOneWidget);
    expect(
      find.text(catalog[third.cardId]!.nameWithId),
      findsWidgets,
      reason: 'a name alone does not say which card it is',
    );
  });

  testWidgets('needs a Leader before the deck can be used', (tester) async {
    await open(tester);
    await read(tester, [readCard(first.cardId)]);
    expect(tester.widget<RealmButton>(key('use')).onPressed, isNull);
    await tester.tap(key('choose_leader'));
    await tester.pumpAndSettle();
    await tester.enterText(key('chooser_search'), leaderId);
    await tester.pumpAndSettle();
    await tester.tap(key('choose_$leaderId'));
    await tester.pumpAndSettle();
    await tester.tap(key('use'));
    await tester.pumpAndSettle();
    expect(result!.leaderId, leaderId);
  });

  testWidgets('says why a picture does not work, and takes another one', (
    tester,
  ) async {
    await open(tester);
    await read(tester, const []);
    expect(key('problem'), findsOneWidget);
    await tester.tap(key('pick'));
    await waitForScan(tester, count: 2);
    scans.started.last.answer.complete(cards);
    await tester.pumpAndSettle();
    await tester.tap(key('again'));
    await tester.pumpAndSettle();
    expect(key('problem'), findsNothing);
    await tester.tap(key('cancel'));
    await tester.pumpAndSettle();
    expect((isClosed, result), (true, null));
  });

  testWidgets('stays as it is if the player chooses no file', (tester) async {
    await open(tester, pick: () async => null);
    await tester.tap(key('pick'));
    await tester.pumpAndSettle();
    expect(key('pick'), findsOneWidget);
    expect(key('problem'), findsNothing);
  });

  testWidgets('stops reading when it closes', (tester) async {
    await open(tester);
    await tester.tap(key('pick'));
    await waitForScan(tester);
    await tester.tap(key('cancel'));
    await tester.pumpAndSettle();
    expect(scans.stopped, 1);
  });

  testWidgets('takes a pasted picture, but not over a deck', (tester) async {
    const channel = MethodChannel('corsair/pictures');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async => file);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> paste() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await open(tester);
    await paste();
    await waitForScan(tester);
    scans.started.single.answer.complete(cards);
    await tester.pumpAndSettle();
    await paste();
    await tester.pumpAndSettle();
    expect(find.text('We Found 6/50 Cards'), findsOneWidget);
    expect(scans.started, hasLength(1));
  });

  for (final (name, size, brightness, seed, scale) in const [
    ('a phone', Size(390, 844), Brightness.light, 0xFF0E6BA8, 1.0),
    ('a phone in the dark', Size(390, 844), Brightness.dark, 0xFFB3261E, 1.0),
    ('a small phone', Size(320, 568), Brightness.light, 0xFFB3261E, 1.0),
    ('a sideways phone', Size(844, 390), Brightness.dark, 0xFF0E6BA8, 1.0),
    ('large text', Size(390, 844), Brightness.light, 0xFF0E6BA8, 2.0),
    ('a desktop', Size(1920, 1080), Brightness.light, 0xFFB3261E, 1.0),
    ('a dark desktop', Size(1280, 800), Brightness.dark, 0xFF0E6BA8, 1.0),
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
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await read(tester, cards);
      // It would also measure what is scrolled out of sight.
      if (size.height >= 800 && size.width > 800) {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tester.ensureVisible(key('change_0'));
      await tester.tap(key('change_0'));
      await tester.pumpAndSettle();
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  for (final isTable in [false, true]) {
    testWidgets('reads a ${isTable ? 'table' : 'list'} for real', (
      tester,
    ) async {
      final entries = [
        (cardId: leaderId, count: 1),
        for (final DeckEntry(:cardId, :count) in deck.mainDeck)
          (cardId: cardId, count: count),
      ];
      final read = await tester.runAsync(() async {
        final height = 40 + entries.length * 34;
        final file = await pictureFile(320, height, (canvas) {
          void write(String text, double x, double y) {
            final painter = TextPainter(
              text: TextSpan(
                text: text,
                style: const TextStyle(
                  fontFamily: RealmTexts.sans,
                  fontSize: 22,
                  color: Color(0xFF202020),
                ),
              ),
              textDirection: .ltr,
            )..layout();
            final place = Offset(x, y);
            painter.paint(canvas, place);
          }

          final line = Paint()..color = const Color(0xFF606060);
          for (final (i, (:cardId, :count)) in entries.indexed) {
            final y = 20.0 + i * 34;
            if (!isTable) {
              write('${count}x$cardId', 20, y);
              continue;
            }
            write(cardId, 20, y);
            write('$count', 180, y);
            canvas.drawRect(Rect.fromLTWH(10, y - 4, 200, 1), line);
          }
          if (isTable) {
            for (final x in [10.0, 160.0, 210.0]) {
              canvas.drawRect(
                Rect.fromLTWH(x, 16, 1, entries.length * 34),
                line,
              );
            }
          }
        });
        final codec = await ui.instantiateImageCodec(file);
        final image = (await codec.getNextFrame()).image;
        final pixels = await image.toByteData(format: .rawStraightRgba);
        return await startScan(
          ScanJob(
            width: image.width,
            height: image.height,
            rgba: Uint8List.sublistView(pixels!),
            cards: ScanJob.cardsAsText(catalog),
            deckSize: 50,
            prints: null,
          ),
        ).cards;
      });
      expect(
        {for (final card in read!) card.cardId: card.copies},
        {for (final (:cardId, :count) in entries) cardId: count},
      );
      expect(
        read.every((card) => card.isCardSure && card.areCopiesSure),
        isTrue,
      );
    });
  }
}
