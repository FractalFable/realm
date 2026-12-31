import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_arena/src/ui/arena_parts.dart';
import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../runs.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

void main() {
  final engine = ArenaEngine(buildDefaultCorsairCatalog());

  late List<ArenaMatch> played;
  late List<DeckList> saved;

  Future<ArenaCubit> pump(
    WidgetTester tester, {
    ArenaRun? run,
    Size size = const Size(390, 5000),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
    String? unfinishedMatch,
    bool isFull = false,
  }) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    played = [];
    saved = [];
    final storage = MemoryAppStorage();
    if (run != null) {
      ArenaStore(storage).save(run);
    }
    storage.isFull = isFull;
    final cubit = ArenaCubit(
      engine: engine,
      store: ArenaStore(storage),
      newSeed: () => 7,
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        key: UniqueKey(),
        title: 'Test',
        branding: AppBranding(name: 'Test', primaryColorArgb: brand),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: ArenaScreen(
              cardBuilder: (card) => Text(card.name),
              smallCardBuilder: (card) => AspectRatio(
                aspectRatio: 0.72,
                child: Text(card.id, maxLines: 1),
              ),
              onPlay: played.add,
              onSaveDeck: (deck) async {
                saved.add(deck);
                return true;
              },
              unfinishedMatch: unfinishedMatch,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  ArenaRun runOf(ArenaCubit cubit) => (cubit.state as ArenaUnderway).run;

  testWidgets('from the Leader over the whole draft to the first match', (
    tester,
  ) async {
    final cubit = await pump(tester);
    await tap(tester, 'corsair_arena_leader_1');
    expect(byName('corsair_arena_rare_offer'), findsOneWidget);
    expect(find.text('0 of 50 cards'), findsOneWidget);
    final first = engine.offerIn(runOf(cubit))!.cards[2];
    await tap(tester, 'corsair_arena_take_2');
    expect(find.text('2 of 50 cards'), findsOneWidget);
    Finder inPanel(String name, String text) =>
        find.descendant(of: byName(name), matching: find.text(text));
    final row = 'corsair_arena_row_${first.id}';
    expect(inPanel(row, first.id), findsOneWidget);
    expect(inPanel(row, '2×'), findsOneWidget);
    expect(
      inPanel('corsair_arena_panel_leader', runOf(cubit).leaderId!),
      findsOneWidget,
    );
    for (final counter in {0, 1000, 2000, first.counter}) {
      final count = counter == first.counter ? 2 : 0;
      expect(inPanel('corsair_arena_counter_$counter', '$count'), findsOne);
    }
    for (var i = 0; i < 60 && runOf(cubit).deckSize < 50; i++) {
      await tap(tester, 'corsair_arena_take_0');
    }
    await tap(tester, 'corsair_arena_play');
    expect(played.single.id, cubit.match!.id);
  });

  testWidgets('light around a card shows its rarity, also to a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Future<List<Color>> linesOf(ArenaTier tier) async {
      await tester.pumpWidget(
        RealmApp(
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: 0xFF1D4ED8),
          home: RealmPage(
            child: ArenaCard(picture: const Text('A card'), tier: tier),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(tierText(tier)), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(tierText(tier))),
        tier == .normal ? findsNothing : findsOneWidget,
      );
      return tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(ArenaCard),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .expand((decoration) => decoration.boxShadow ?? const <BoxShadow>[])
          // The line itself, without the light around it.
          .where((shadow) => shadow.blurRadius == 0)
          .map((shadow) => shadow.color)
          .toList();
    }

    expect(await linesOf(.normal), isEmpty);
    for (final tier in ArenaTier.values.skip(1)) {
      expect(await linesOf(tier), [tierGlow(tier)]);
    }
    expect(ArenaTier.values.map(tierGlow).toSet(), hasLength(4));
    handle.dispose();
  });

  testWidgets('copies in the deck are only said where it is not in sight', (
    tester,
  ) async {
    var run = begun(engine);
    bool hasOne() =>
        engine.offerIn(run)!.cards.any((card) => run.deck[card.id] != null);
    for (var i = 0; i < 20 && !hasOne(); i++) {
      run = engine.pick(run, engine.offerIn(run)!.cards.first.id);
    }
    await pump(tester, run: run, size: const Size(390, 844));
    expect(find.textContaining('You have '), findsWidgets);
    await pump(tester, run: run, size: const Size(1830, 950));
    expect(find.textContaining('You have '), findsNothing);
  });

  testWidgets('a full HD screen shows all of a whole deck at once', (
    tester,
  ) async {
    await pump(
      tester,
      run: after(engine, drafted(engine), hasWon: true),
      // Without the frame of the app.
      size: const Size(1830, 950),
    );
    final panel = tester.getRect(byName('corsair_arena_deck_panel'));
    expect(panel.width, 480);
    expect(panel.bottom, lessThan(950));
  });

  testWidgets('a tap on a counter of the deck dims the other cards', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      run: after(engine, drafted(engine), hasWon: true),
      size: const Size(1830, 950),
    );
    final cards = [
      for (final id in runOf(cubit).deck.keys) engine.catalog.require(id),
    ];
    void expectBright(bool Function(CardDefinition card) isBright) {
      for (final card in cards) {
        final fade = find.descendant(
          of: byName('corsair_arena_row_${card.id}'),
          matching: find.byType(AnimatedOpacity),
        );
        expect(
          tester.widget<AnimatedOpacity>(fade.first).opacity == 1,
          isBright(card),
          reason: card.nameWithId,
        );
      }
    }

    const highlight = CounterHighlight(1000);
    expect(cards.where(highlight.holds), isNotEmpty);
    expectBright((_) => true);
    await tap(tester, 'corsair_arena_counter_1000');
    expectBright(highlight.holds);
    await tap(tester, 'corsair_arena_counter_1000');
    expectBright((_) => true);
  });

  testWidgets('a phone shows the three cards side by side', (tester) async {
    await pump(tester, size: const Size(390, 844));
    await tester.pumpAndSettle();
    double left(int index) => tester
        .getTopLeft(find.byKey(ValueKey('corsair_arena_leader_$index')))
        .dx;
    expect(left(0), lessThan(left(1)));
    expect(left(1), lessThan(left(2)));
  });

  testWidgets('a double tap takes one card, not two', (tester) async {
    final cubit = await pump(tester, run: begun(engine));
    await tester.tap(byName('corsair_arena_take_0'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(byName('corsair_arena_take_0'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(runOf(cubit).steps, 1);
  });

  testWidgets('a card comes in the place of another', (tester) async {
    final run = after(engine, drafted(engine), hasWon: false);
    final cubit = await pump(tester, run: run);
    expect(find.text('You lost. Improve your deck'), findsOneWidget);
    expect(find.textContaining('There are 3 offers'), findsOneWidget);
    final takes = engine.offerIn(run)!.cards.first;
    final gives = run.deck.keys.firstWhere(
      (id) => engine.copiesToTrade(run, takes: takes.id, gives: id) == 2,
    );
    await tap(tester, 'corsair_arena_take_0');
    // Going back changes nothing.
    await tap(tester, 'corsair_arena_trade_back');
    expect(runOf(cubit).trades, 3);
    await tap(tester, 'corsair_arena_take_0');
    await tap(tester, 'corsair_arena_give_$gives');
    final next = runOf(cubit);
    expect(next.trades, 2);
    expect(next.deck[takes.id], (run.deck[takes.id] ?? 0) + 2);
    expect(next.deck[gives] ?? 0, run.deck[gives]! - 2);

    await tap(tester, 'corsair_arena_skip');
    expect(find.textContaining('This is the last offer'), findsOneWidget);
    await tap(tester, 'corsair_arena_skip');
    expect(byName('corsair_arena_play'), findsOneWidget);
    expect(runOf(cubit).deckSize, 50);
  });

  testWidgets('a double tap skips one offer, not two', (tester) async {
    final cubit = await pump(
      tester,
      run: after(engine, drafted(engine), hasWon: false),
    );
    await tester.tap(byName('corsair_arena_skip'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(byName('corsair_arena_skip'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(runOf(cubit).trades, 2);
  });

  testWidgets('a double tap on a card trades nothing yet', (tester) async {
    final cubit = await pump(
      tester,
      run: after(engine, drafted(engine), hasWon: false),
    );
    await tester.tap(byName('corsair_arena_take_0'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 190));
    await tester.tap(find.textContaining('Replace').first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(runOf(cubit).trades, 3);
  });

  testWidgets('a match in the middle goes on', (tester) async {
    final run = drafted(engine);
    await pump(tester, run: run);
    expect(find.text('Continue Match'), findsNothing);
    await pump(tester, run: run, unfinishedMatch: engine.matchIdOf(run));
    expect(find.text('Continue Match'), findsOneWidget);
  });

  testWidgets('a run ends early only after a question', (tester) async {
    final cubit = await pump(tester, run: drafted(engine));
    await tap(tester, 'corsair_arena_end');
    await tap(tester, 'corsair_arena_keep_going');
    expect(runOf(cubit).isOver, isFalse);
    await tap(tester, 'corsair_arena_end');
    await tap(tester, 'corsair_arena_confirm_end');
    expect(runOf(cubit).isOver, isTrue);

    await tap(tester, 'corsair_arena_save_deck');
    await tester.tap(byName('corsair_arena_save_deck'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Saved to My Decks'), findsOneWidget);
    expect(validateDeck(saved.single, engine.catalog), isEmpty);
    expect(saved.single.name, contains('(${runOf(cubit).leaderId})'));
    await tap(tester, 'corsair_arena_again');
    expect(byName('corsair_arena_leader_0'), findsOneWidget);
  });

  testWidgets('an unfinished draft cannot be saved as a deck', (tester) async {
    await pump(tester, run: engine.retire(begun(engine)));
    expect(byName('corsair_arena_save_deck'), findsNothing);
    expect(byName('corsair_arena_again'), findsOneWidget);
  });

  testWidgets('a full device is no secret', (tester) async {
    await pump(tester, run: drafted(engine), isFull: true);
    expect(byName('corsair_arena_not_saved'), findsNothing);
    await tap(tester, 'corsair_arena_end');
    await tap(tester, 'corsair_arena_confirm_end');
    expect(byName('corsair_arena_not_saved'), findsOneWidget);
  });

  Future<void> expectAccessible(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  const looks = [
    (Size(1920, 1080), Brightness.light, 0xFF1D4ED8, 1.0),
    (Size(1280, 900), Brightness.dark, 0xFF9A3412, 1.0),
    (Size(390, 844), Brightness.light, 0xFF9A3412, 1.0),
    (Size(320, 568), Brightness.dark, 0xFF1D4ED8, 2.0),
    (Size(667, 375), Brightness.light, 0xFF1D4ED8, 2.0),
  ];

  for (final MapEntry(key: name, value: run) in runsForEachPage(
    engine,
  ).entries) {
    testWidgets('$name fits every size and brand, and is accessible', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final (size, brightness, brand, scale) in looks) {
        await pump(
          tester,
          run: run,
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        await expectAccessible(tester);
        if (engine.stageOf(run ?? ArenaRun(seed: 7)) == .trade) {
          await tap(tester, 'corsair_arena_take_0');
          await expectAccessible(tester);
        }
      }
      handle.dispose();
    });

    testWidgets('$name leaves every control in reach on a phone', (
      tester,
    ) async {
      for (final (size, scale) in const [
        (Size(390, 844), 1.0),
        (Size(667, 375), 1.0),
        (Size(320, 568), 2.0),
      ]) {
        await pump(tester, run: run, size: size, textScale: scale);
        expect(
          await controlsOutOfReach(tester.pumpAndSettle),
          isEmpty,
          reason: '$size x$scale',
        );
      }
    });
  }

  testWidgets('the deck and the question fit, too', (tester) async {
    final handle = tester.ensureSemantics();
    for (final (size, brightness, brand, scale) in looks) {
      for (final button in ['corsair_arena_deck', 'corsair_arena_end']) {
        await pump(
          tester,
          run: drafted(engine),
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        await tap(tester, button);
        await expectAccessible(tester);
      }
    }
    handle.dispose();
  });
}
