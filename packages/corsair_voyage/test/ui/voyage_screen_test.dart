import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:corsair_voyage/src/ui/encounter_scene.dart';
import 'package:corsair_voyage/src/ui/sea_painting.dart';
import 'package:corsair_voyage/src/ui/voyage_parts.dart';
import 'package:corsair_voyage/src/ui/voyage_texts.dart';
import 'package:flutter/rendering.dart';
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
  final engine = VoyageEngine(buildDefaultCorsairCatalog());
  final runs = runsAtEveryStop(engine);

  late List<VoyageFight> fought;

  Future<VoyageCubit> pump(
    WidgetTester tester, {
    VoyageRun? run,
    Size size = const Size(390, 5000),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
    String? unfinishedFight,
    bool isFull = false,
    VoyageProgress? progress,
    bool settle = true,
  }) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    fought = [];
    final storage = MemoryAppStorage();
    if (run != null) {
      VoyageStore(storage).save(run);
    }
    if (progress != null) {
      VoyageStore(storage).saveProgress(progress);
    }
    final cubit = VoyageCubit(
      engine: engine,
      store: VoyageStore(storage),
      newSeed: () => 7,
    );
    storage.isFull = isFull;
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
            child: VoyageScreen(
              cardBuilder: (card) => Text(card.name),
              smallCardBuilder: (card) => Text('small ${card.id}'),
              onFight: fought.add,
              unfinishedFight: unfinishedFight,
            ),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
    return cubit;
  }

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  VoyageRun runOf(VoyageCubit cubit) => (cubit.state as VoyageUnderway).run;

  /// A run at a market or a harbor with enough gold for everything.
  VoyageRun richAt(Type stop) => runs[stop]!.copyWith(gold: 500, lives: 2);

  testWidgets('from the Leader over the map to the first fight', (
    tester,
  ) async {
    final cubit = await pump(tester);
    await tap(tester, 'corsair_voyage_start_1');
    expect(find.textContaining('Sea 1: '), findsOneWidget);
    expect(find.text('Deck (36)'), findsOneWidget);

    // The second row is too far away.
    await tap(tester, 'corsair_voyage_place_1_0');
    expect(runOf(cubit).row, -1);
    await tap(tester, 'corsair_voyage_place_0_1');
    expect(runOf(cubit).row, 0);
    expect(find.text(cubit.fight!.opponent.name), findsOneWidget);
    await tap(tester, 'corsair_voyage_fight');
    expect(fought.single.id, cubit.fight!.id);
  });

  testWidgets('the ship sails before it arrives, and only to one island', (
    tester,
  ) async {
    for (final size in const [Size(390, 5000), Size(1280, 900)]) {
      final cubit = await pump(
        tester,
        size: size,
        run: engine.start(seed: 7, leaderId: engine.startLeaders(7).first.id),
      );
      final island = byName('corsair_voyage_place_0_1');
      expect(
        find.descendant(
          of: island,
          matching: find.text(engine.islandsOf(runOf(cubit))[0][1]),
        ),
        findsOneWidget,
      );
      await tester.tap(island);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(runOf(cubit).row, -1);
      await tester.tap(byName('corsair_voyage_place_0_0'));
      await tester.pumpAndSettle();
      expect(runOf(cubit).path, [1]);
      expect(runOf(cubit).stop, isA<BeforeFight>());
    }
  });

  testWidgets('the map fills a wide window, and all islands are on it', (
    tester,
  ) async {
    final sea = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is SeaPainter,
    );
    for (final (size, island) in const [
      (Size(1100, 700), 112),
      (Size(1280, 800), 112),
      (Size(1830, 830), 160),
      (Size(1830, 965), 160),
      (Size(2560, 1300), 220),
    ]) {
      for (final seed in [1, 2, 3, 4, 5, 6]) {
        final cubit = await pump(
          tester,
          size: size,
          run: engine.start(
            seed: seed,
            leaderId: engine.startLeaders(seed).first.id,
          ),
        );
        final map = tester.getRect(sea);
        expect(map.width, size.width - 32);
        // No empty strip below it, and nothing to scroll.
        expect(map.bottom, closeTo(size.height - 16, 1), reason: '$size');
        final rows = engine.mapOf(runOf(cubit)).rows;
        for (final (row, places) in rows.indexed) {
          final slots = [
            for (var column = 0; column < places.length; column++)
              tester.getRect(byName('corsair_voyage_place_${row}_$column')),
          ];
          for (final (column, slot) in slots.indexed) {
            expect(slot.top, greaterThanOrEqualTo(map.top));
            expect(slot.bottom, lessThanOrEqualTo(map.bottom));
            expect(slot.height, greaterThan(island));
            if (column > 0) {
              expect(slot.overlaps(slots[column - 1]), isFalse);
            }
          }
        }
      }
    }
  });

  testWidgets('a wide map has room for large text', (tester) async {
    for (final size in const [Size(992, 700), Size(1280, 800)]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        final cubit = await pump(
          tester,
          size: size,
          textScale: scale,
          run: engine.start(seed: 7, leaderId: engine.startLeaders(7).first.id),
        );
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        await tap(tester, 'corsair_voyage_place_0_0');
        expect(runOf(cubit).path, [0], reason: '$size x$scale');
      }
    }
  });

  testWidgets('there is light where the ship is and where it can go', (
    tester,
  ) async {
    final start = engine.start(
      seed: 7,
      leaderId: engine.startLeaders(7).first.id,
    );
    Finder lights() => find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is GlowPainter,
    );
    for (final run in [start, runs[OnMap]!]) {
      await pump(tester, run: run);
      final open = engine.mapOf(run).nextFrom(run.row + 1, run.column);
      expect(lights(), findsNWidgets(open.length + 1));
      expect(byName('corsair_voyage_glow_${run.row}_${run.column}'), findsOne);
      for (final column in open) {
        expect(byName('corsair_voyage_glow_${run.row + 1}_$column'), findsOne);
      }
    }
  });

  testWidgets('rings show the way for a moment, unless nothing may move', (
    tester,
  ) async {
    Animation<double> rings() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<GlowPainter>()
        .first
        .rings;
    await pump(tester, run: runs[OnMap]);
    // It has settled, so that nothing draws any more.
    expect(rings().value, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, run: runs[OnMap]);
    expect(rings().value, 0);

    // Motion is turned off while they run.
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpWidget(const SizedBox());
    await pump(tester, run: runs[OnMap], settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(rings().value, inExclusiveRange(0, 1));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(rings().value, 0);
    expect(rings().isAnimating, isFalse);
  });

  testWidgets('the names on the map grow with the size of text', (
    tester,
  ) async {
    for (final size in const [Size(390, 5000), Size(1280, 900)]) {
      final names = engine.islandsOf(runs[OnMap]!);
      // In the fullest row, and the last one.
      final some = [
        for (final row in names)
          if (row.length == 3) row.first,
        names.last.single,
      ];
      final widths = {for (final name in some) name: <double>[]};
      for (final scale in [1.0, 2.0]) {
        await pump(tester, size: size, run: runs[OnMap], textScale: scale);
        for (final name in some) {
          final text = find.text(name);
          // A letter on the screen, whatever the lines are.
          final shrunk =
              tester.getRect(text).width / tester.getSize(text).width;
          widths[name]!.add(shrunk * scale);
        }
        // No word is cut in two.
        for (final name in names.expand((row) => row)) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(name),
              matching: find.byType(RichText),
            ),
          );
          for (final word in RegExp(r'[^\s-]+').allMatches(name)) {
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            );
            expect(
              boxes.map((box) => box.top).toSet(),
              hasLength(1),
              reason: word[0],
            );
          }
        }
      }
      expect(some.length, greaterThan(1));
      for (final [normal, large] in widths.values) {
        expect(large, greaterThan(normal * 1.3));
      }
    }
  });

  testWidgets('without animations, the ship is there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final cubit = await pump(tester, run: runs[OnMap]);
    final run = runOf(cubit);
    final column = engine.mapOf(run).nextFrom(run.row + 1, run.column).first;
    await tester.tap(byName('corsair_voyage_place_${run.row + 1}_$column'));
    await tester.pump();
    expect(runOf(cubit).row, run.row + 1);
  });

  testWidgets('a fight in the middle goes on, and losses are shown', (
    tester,
  ) async {
    final run = runs[BeforeFight]!.copyWith(
      lives: 1,
      stop: const BeforeFight(lost: 2),
    );
    await pump(tester, run: run, unfinishedFight: engine.fight(run)!.id);
    expect(find.text('Continue Fight'), findsOneWidget);
    expect(find.text('You have lost to them 2 times'), findsOneWidget);
    expect(find.textContaining('your last life'), findsOneWidget);
  });

  testWidgets('a reward gives one card and one treasure', (tester) async {
    final run = runs[AtReward]!;
    final card = engine.content.cards.first.id;
    final treasure = engine.content.treasures
        .firstWhere((treasure) => !run.treasures.contains(treasure.id))
        .id;
    final cubit = await pump(
      tester,
      run: run.copyWith(
        stop: AtReward(gold: 20, cards: [card], treasures: [treasure]),
      ),
    );
    expect(find.text('+20 gold'), findsOneWidget);
    expect(find.text('Rare: only on voyages'), findsOneWidget);
    await tap(tester, 'corsair_voyage_take_$card');
    expect(runOf(cubit).deckSize, run.deckSize + copiesPerOffer);
    await tap(tester, 'corsair_voyage_take_$treasure');
    expect(runOf(cubit).treasures, contains(treasure));
    await tap(tester, 'corsair_voyage_leave');
    expect(runOf(cubit).stop, isNot(isA<AtReward>()));
  });

  testWidgets('three offers are tidy, whatever is said about each', (
    tester,
  ) async {
    final run = runs[AtReward]!;
    final rare = engine.content.cards.first.id;
    final common = run.deck.keys
        .where((id) => !engine.isCustom(id))
        .take(2)
        .toList();
    final cards = [rare, ...common];
    final atReward = run.copyWith(
      deck: {...run.deck, common.first: 2}..remove(common.last),
      stop: AtReward(gold: 20, cards: cards, treasures: const []),
    );
    Rect button(String id) => tester.getRect(byName('corsair_voyage_take_$id'));
    Rect offer(String id) => tester.getRect(byName('corsair_voyage_offer_$id'));

    // Side by side, with level buttons.
    for (final scale in [1.0, 2.0]) {
      await pump(
        tester,
        run: atReward,
        size: const Size(1920, 5000),
        textScale: scale,
      );
      expect(find.text('Rare: only on voyages'), findsOneWidget);
      expect({for (final id in cards) offer(id).top}, hasLength(1));
      expect({for (final id in cards) button(id).top}, hasLength(1));
      expect({for (final id in cards) button(id).left}, hasLength(3));
      for (final id in cards) {
        expect(button(id).bottom, offer(id).bottom);
      }
    }

    // Below each other on a phone, with the name and number beside the card.
    await pump(tester, run: atReward);
    expect({for (final id in cards) button(id).left}, hasLength(1));
    expect({for (final id in cards) button(id).width}, hasLength(1));
    for (final id in cards) {
      expect(find.text(engine.cardIn(run, id).nameWithId), findsOneWidget);
      expect(button(id).bottom, offer(id).bottom);
      // As tall as the card beside it, however little there is to say.
      expect(offer(id).height, greaterThanOrEqualTo(162));
    }
    expect(offer(cards[1]).top, greaterThan(offer(cards[0]).bottom));
  });

  testWidgets('an upgrade of an offer is never cut off', (tester) async {
    final run = runs[AtReward]!;
    final (id, upgraded) = [
      for (final id in run.deck.keys)
        for (final upgrade in engine.upgradesFor(run, id))
          (
            id,
            run.copyWith(
              upgrades: {
                id: [upgrade.id],
              },
              stop: AtReward(gold: 20, cards: [id], treasures: const []),
            ),
          ),
    ].firstWhere((it) => upgradesText(engine.cardIn(it.$2, it.$1)) != null);
    final added = upgradesText(engine.cardIn(upgraded, id))!;
    expect(added, isNotEmpty);
    for (final size in const [Size(390, 5000), Size(1920, 5000)]) {
      await pump(tester, run: upgraded, size: size);
      final text = tester.widget<Text>(find.text(added));
      expect(text.maxLines, isNull);
    }
  });

  testWidgets('gold has its color and icon where the player gets it', (
    tester,
  ) async {
    for (final (stop, amount) in const [
      (AtReward(gold: 29, cards: [], treasures: []), '+29 gold'),
      (AfterEncounter(['You get 10 gold.']), '10 gold'),
    ]) {
      await pump(tester, run: runs[AtReward]!.copyWith(stop: stop));
      final text = find.textContaining(amount);
      final ember = tester.element(text).colors.ember;
      Color? color;
      tester
          .widget<RichText>(
            find.descendant(of: text, matching: find.byType(RichText)).first,
          )
          .text
          .visitChildren((span) {
            if (span is TextSpan && (span.text ?? '').contains(amount)) {
              color = span.style?.color;
            }
            return true;
          });
      expect(color, ember);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Icon &&
              widget.icon == RealmIcons.coins &&
              widget.color == ember,
        ),
        // The other one is in the bar at the top.
        findsNWidgets(2),
      );
    }
  });

  testWidgets('every stop but the map is on its island', (tester) async {
    for (final MapEntry(key: stop, value: run) in runs.entries) {
      await pump(tester, run: run, size: const Size(1920, 945));
      expect(
        find.byType(EncounterScene),
        stop == OnMap ? findsNothing : findsOneWidget,
        reason: '$stop',
      );
    }
  });

  testWidgets('nothing covers the ship and the island', (tester) async {
    Rect painted<T extends CustomPainter>() => tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is T,
      ),
    );
    final more = [
      runs[AtReward]!.copyWith(
        stop: const AtReward(gold: 29, cards: [], treasures: []),
      ),
      runs[AtReward]!.copyWith(
        stop: AtReward(
          gold: 29,
          cards: [engine.content.cards.first.id],
          treasures: const [],
        ),
      ),
      beatenBoss(engine),
    ];
    for (final size in const [
      Size(1920, 1080),
      Size(1280, 800),
      Size(390, 844),
    ]) {
      for (final run in [...runs.values, ...more]) {
        if (run.stop is OnMap) {
          continue;
        }
        await pump(tester, run: run, size: size);
        final reason = '${run.stop.runtimeType} $size';
        final sheets = find.byWidgetPredicate(
          (widget) => widget is RealmCard || widget is VoyageChoice,
        );
        expect(sheets, findsWidgets, reason: reason);
        for (final sheet in tester.widgetList(sheets)) {
          final rect = tester.getRect(find.byWidget(sheet));
          expect(
            rect.overlaps(painted<ShipPainter>()),
            isFalse,
            reason: reason,
          );
          // The lowest that IslandPainter paints is the lagoon, 0.34 + 0.6 / 2 *
          // 1.06 below the middle of a square from -1 to 1. That is at 83 % of
          // its height, and only water is below.
          final island = painted<IslandPainter>();
          expect(
            rect.overlaps(
              island.topLeft & Size(island.width, island.height * 0.85),
            ),
            isFalse,
            reason: reason,
          );
        }
      }
    }
  });

  testWidgets('the opponent is larger in a tall window', (tester) async {
    final run = runs[BeforeFight]!;
    for (final (height, width) in const [(1080.0, 300.0), (800.0, 240.0)]) {
      final cubit = await pump(tester, run: run, size: Size(1920, height));
      final fight = cubit.fight!;
      final leader = fight.catalog.require(fight.opponentDeck.leaderId);
      final card = find.ancestor(
        of: find.text(leader.name),
        matching: find.byWidgetPredicate(
          (widget) => widget is SizedBox && widget.width == width,
        ),
      );
      expect(card, findsOneWidget, reason: '$height');
    }
  });

  testWidgets('a choice has the color of the best that it brings', (_) async {
    for (final (choice, tone) in const [
      (
        EncounterChoice(label: '', gold: -70, treasures: 1),
        VoyageTone.treasure,
      ),
      (EncounterChoice(label: '', customCards: 1), VoyageTone.treasure),
      (EncounterChoice(label: '', gold: 5, lives: 1), VoyageTone.life),
      (EncounterChoice(label: '', cards: 1, upgrades: 1), VoyageTone.upgrade),
      (EncounterChoice(label: '', cards: 1), VoyageTone.card),
      (EncounterChoice(label: '', gold: 10), VoyageTone.gold),
      (EncounterChoice(label: ''), VoyageTone.calm),
    ]) {
      expect(mainOutcome(choice).tone, tone);
    }
  });

  testWidgets('a market sells what the player can pay', (tester) async {
    final market = AtMarket(
      cards: [engine.content.cards.first.id],
      treasures: [
        engine.content.treasures
            .firstWhere(
              (treasure) => !runs[AtMarket]!.treasures.contains(treasure.id),
            )
            .id,
      ],
    );
    final run = richAt(AtMarket).copyWith(stop: market);
    final cubit = await pump(tester, run: run.copyWith(gold: 74));
    await tap(tester, 'corsair_voyage_buy_${market.cards.single}');
    expect(runOf(cubit).gold, 74);

    final rich = await pump(tester, run: run);
    await tap(tester, 'corsair_voyage_buy_${market.cards.single}');
    await tap(tester, 'corsair_voyage_buy_${market.treasures.single}');
    expect(
      runOf(rich).gold,
      run.gold -
          VoyagePrices.customCard -
          VoyagePrices.treasure +
          engine.treasure(market.treasures.single).gold,
    );
    expect(byName('corsair_voyage_buy_${market.cards.single}'), findsNothing);
  });

  testWidgets('an upgrade is chosen card first, and going back is possible', (
    tester,
  ) async {
    final run = richAt(AtHarbor);
    final cubit = await pump(tester, run: run);
    final id = run.deck.keys.firstWhere(
      (id) => engine.upgradesFor(run, id).isNotEmpty,
    );
    final upgrade = engine.upgradesFor(run, id).first;
    await tap(tester, 'corsair_voyage_upgrade');
    await tap(tester, 'corsair_voyage_pick_$id');
    await tap(tester, 'corsair_voyage_picker_back');
    expect(find.text('Upgrade a card'), findsOneWidget);
    await tap(tester, 'corsair_voyage_pick_$id');
    await tap(tester, 'corsair_voyage_upgrade_${upgrade.id}');
    expect(runOf(cubit).upgrades[id], contains(upgrade.id));
    expect(runOf(cubit).stop, isA<OnMap>());
    expect(find.textContaining('Sea ${run.sea}: '), findsOneWidget);
  });

  testWidgets('a card leaves only after a question', (tester) async {
    final run = withRemovable(engine, richAt(AtHarbor));
    final cubit = await pump(tester, run: run);
    final id = run.deck.keys.firstWhere((id) => engine.canRemove(run, id));
    await tap(tester, 'corsair_voyage_remove');
    await tap(tester, 'corsair_voyage_pick_$id');
    await tap(tester, 'corsair_voyage_keep_card');
    expect(runOf(cubit).deck, contains(id));
    await tap(tester, 'corsair_voyage_pick_$id');
    await tap(tester, 'corsair_voyage_confirm_removal');
    expect(runOf(cubit).deck, isNot(contains(id)));
    expect(find.textContaining('Sea ${run.sea}: '), findsOneWidget);
  });

  testWidgets('rest wins back a life, but not a fourth', (tester) async {
    final cubit = await pump(tester, run: richAt(AtHarbor));
    await tap(tester, 'corsair_voyage_rest');
    expect(runOf(cubit).lives, 3);
    final whole = await pump(tester, run: richAt(AtHarbor).copyWith(lives: 3));
    await tap(tester, 'corsair_voyage_rest');
    expect(runOf(whole).stop, isA<AtHarbor>());
  });

  testWidgets('an encounter tells its price first and its news after', (
    tester,
  ) async {
    final run = runs[OnMap]!.copyWith(
      gold: 0,
      stop: const AtEncounter('smith'),
    );
    final cubit = await pump(tester, run: run);
    expect(find.text('-50 gold'), findsOneWidget);
    expect(find.text('Upgrades 2 random cards'), findsOneWidget);
    expect(find.textContaining('Not possible now'), findsOneWidget);
    await tap(tester, 'corsair_voyage_choice_0');
    expect(runOf(cubit).stop, isA<AtEncounter>());
    await tap(tester, 'corsair_voyage_choice_1');
    expect(find.textContaining('becomes better'), findsOneWidget);
    final [changed] = (runOf(cubit).stop as AfterEncounter).cards;
    final card = engine.cardIn(runOf(cubit), changed);
    expect(card.changes, isNotNull);
    final shown = byName('corsair_voyage_news_$changed');
    expect(
      find.descendant(of: shown, matching: find.text(card.name)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shown, matching: find.text(upgradesText(card)!)),
      findsOneWidget,
    );
    await tap(tester, 'corsair_voyage_leave');
    expect(find.textContaining('Sea ${run.sea}: '), findsOneWidget);
  });

  testWidgets('the news show a small picture of a card that is gone', (
    tester,
  ) async {
    final run = runs[OnMap]!;
    final card = engine.card(run.deck.keys.first);
    final line = '${card.nameWithId} leaves your deck.';
    await pump(
      tester,
      run: run.copyWith(stop: AfterEncounter(['You lose 1 life.', line])),
    );
    expect(find.text(line), findsOneWidget);
    expect(find.textContaining('small '), findsOneWidget);
  });

  testWidgets('a treasure that an encounter brings is seen and explained', (
    tester,
  ) async {
    final run = runs[OnMap]!;
    final crown = engine.treasure('crown');
    await pump(
      tester,
      run: run.copyWith(
        treasures: [crown.id],
        stop: AfterEncounter(const ['You lose 1 life.'], treasures: [crown.id]),
      ),
    );
    expect(find.text('You lose 1 life.'), findsOneWidget);
    expect(find.text('You find ${crown.name}. ${crown.text}'), findsOneWidget);
    expect(byName('corsair_voyage_found_crown'), findsOneWidget);
  });

  testWidgets('a new voyage can start at any time, after a question', (
    tester,
  ) async {
    final cubit = await pump(tester, run: runs[OnMap]);
    await tap(tester, 'corsair_voyage_new');
    await tap(tester, 'corsair_voyage_keep_going');
    expect(runOf(cubit).stop, isA<OnMap>());
    await tap(tester, 'corsair_voyage_new');
    await tap(tester, 'corsair_voyage_confirm_new');
    expect(cubit.state, isA<VoyageChoosing>());
  });

  testWidgets('a voyage that is over has one way to the next', (tester) async {
    final cubit = await pump(tester, run: runs[VoyageOver]);
    expect(byName('corsair_voyage_new'), findsNothing);
    await tap(tester, 'corsair_voyage_again');
    expect(cubit.state, isA<VoyageChoosing>());
  });

  testWidgets('a level is chosen with what it means', (tester) async {
    final cubit = await pump(tester);
    expect(find.text('How hard is it? Level 1'), findsOneWidget);
    expect(byName('corsair_voyage_level_1'), findsNothing);
    expect(byName('corsair_voyage_any_leader'), findsNothing);
    expect(byName('corsair_voyage_beaten'), findsNothing);
    expect(cubit.state, isA<VoyageChoosing>());

    final later = await pump(tester, progress: VoyageProgress(won: 3));
    expect(find.text('How hard is it? Level 4'), findsOneWidget);
    expect(find.text('• You set out without gold.'), findsOneWidget);
    await tap(tester, 'corsair_voyage_level_2');
    expect(find.text('How hard is it? Level 2'), findsOneWidget);
    expect(find.text('• You set out without gold.'), findsNothing);
    expect(byName('corsair_voyage_level_5'), findsNothing);
    await tap(tester, 'corsair_voyage_start_0');
    expect(runOf(later).level, 2);
    expect(find.text('Level 2'), findsOneWidget);
  });

  testWidgets('any Leader and beaten bosses can set out', (tester) async {
    final cubit = await pump(tester, progress: muchProgress(engine));
    await tap(tester, 'corsair_voyage_any_leader');
    final leader = engine.leaders.firstWhere(
      (leader) => leader.colors.contains(CardColor.black),
    );
    expect(byName('corsair_voyage_pick_${leader.id}'), findsNothing);
    await tap(tester, 'corsair_voyage_color_black');
    await tap(tester, 'corsair_voyage_pick_${leader.id}');
    expect(runOf(cubit).leaderId, leader.id);
    expect(byName('corsair_voyage_deck'), findsOneWidget);

    final again = await pump(tester, progress: muchProgress(engine));
    await tap(tester, 'corsair_voyage_start_VX01-L09');
    expect(runOf(again).leaderId, 'VX01-L09');
  });

  testWidgets('a win says what it opens', (tester) async {
    final first = beatenBoss(engine, sea: 1);
    await pump(tester, run: first);
    expect(
      find.descendant(
        of: byName('corsair_voyage_unlocked'),
        matching: find.textContaining(engine.unlockedIn(first)!.nameWithId),
      ),
      findsOneWidget,
    );

    await pump(tester, run: beatenBoss(engine, level: 2));
    expect(find.text('Level 3 is open'), findsOneWidget);
    expect(find.text('You set out without gold.'), findsOneWidget);
    expect(byName('corsair_voyage_unlocked'), findsOneWidget);

    await pump(tester, run: beatenBoss(engine, level: maxVoyageLevel));
    expect(find.text('You have won on the highest level'), findsOneWidget);
  });

  testWidgets('a survival run is chosen, counts, and ends with its record', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      progress: VoyageProgress(won: 1, survived: const {2: 1}),
    );
    expect(byName('corsair_voyage_record'), findsNothing);
    await tap(tester, 'corsair_voyage_survival');
    expect(find.text('Your record on level 2: 1 fight won.'), findsOneWidget);
    await tap(tester, 'corsair_voyage_level_1');
    expect(find.text('You have no record on level 1 yet.'), findsOneWidget);
    await tap(tester, 'corsair_voyage_start_0');
    expect(runOf(cubit).isSurvival, isTrue);
    expect(byName('corsair_voyage_wins'), findsOneWidget);

    final runs = survivalRuns(engine);
    await pump(tester, run: runs['survival at sea 3']);
    expect(find.text('Level 2 is open'), findsOneWidget);
    await pump(tester, run: runs['survival fight']);
    expect(find.textContaining('+5000 power'), findsOneWidget);
    final over = runs['survival over']!;
    await pump(tester, run: over);
    expect(find.text('Your survival run is over'), findsOneWidget);
    expect(find.text('This is your record on level 1.'), findsOneWidget);
    await pump(
      tester,
      run: over,
      progress: VoyageProgress(survived: {1: over.wins + 1}),
    );
    expect(
      find.text('Your record on level 1: ${over.wins + 1} fights won.'),
      findsOneWidget,
    );
  });

  testWidgets('a treasure island says why there is only gold', (tester) async {
    final treasure = engine.content.treasures.map((item) => item.id).toList();
    for (var seed = 1; ; seed++) {
      final run = engine
          .start(seed: seed, leaderId: engine.startLeaders(seed).first.id)
          .copyWith(treasures: treasure)
          .movedTo(sea: 1, row: 2, column: 0, stop: const OnMap());
      final map = engine.mapOf(run);
      final column = map.rows[3].indexOf(.treasure);
      if (map.nextFrom(3, 0).contains(column)) {
        await pump(tester, run: engine.sail(run, column));
        break;
      }
    }
    expect(find.text('A treasure'), findsOneWidget);
    expect(find.text('+$goldForTreasure gold'), findsOneWidget);
    expect(find.textContaining('every treasure'), findsOneWidget);
    // The ship has only just come here, unlike after a fight.
    bool arrives() =>
        tester.widget<EncounterScene>(find.byType(EncounterScene)).arrives;
    expect(arrives(), isTrue);
    await pump(tester, run: beatenBoss(engine, sea: 1));
    expect(arrives(), isFalse);
  });

  testWidgets('a full device is no secret', (tester) async {
    final cubit = await pump(tester, run: runs[AtHarbor], isFull: true);
    expect(byName('corsair_voyage_not_saved'), findsNothing);
    cubit.act(engine.leave);
    await tester.pumpAndSettle();
    expect(byName('corsair_voyage_not_saved'), findsOneWidget);

    final won = await pump(tester, run: runs[AtHarbor], isFull: true);
    won
      ..act((_) => beatenBoss(engine))
      ..startAgain();
    await tester.pumpAndSettle();
    expect(find.textContaining('your levels and Leaders'), findsOneWidget);
  });

  const looks = [
    (Size(390, 5000), Brightness.light, 0xFF1D4ED8, 1.0),
    (Size(320, 12000), Brightness.dark, 0xFFF59E0B, 2.0),
    (Size(740, 5000), Brightness.dark, 0xFF1D4ED8, 1.0),
    (Size(1280, 5000), Brightness.light, 0xFFF59E0B, 1.0),
  ];

  test('every choice says what it does, and what of it is bad', () {
    List<(String, OutcomeKind)> parts(EncounterChoice choice) => [
      for (final part in outcomeParts(choice)) (part.text, part.kind),
    ];
    expect(parts(const EncounterChoice(label: '')), [
      ('Nothing happens', OutcomeKind.nothing),
    ]);
    expect(
      parts(
        const EncounterChoice(
          label: '',
          gold: -5,
          lives: -1,
          lostCards: 2,
          treasures: 1,
          customCards: 1,
          cards: 2,
          upgrades: 3,
        ),
      ),
      [
        ('-5 gold', OutcomeKind.loss),
        ('Costs 1 life', OutcomeKind.loss),
        ('You lose 2 random cards with all copies', OutcomeKind.loss),
        ('1 treasure', OutcomeKind.gain),
        ('1 rare card', OutcomeKind.gain),
        ('2 new cards', OutcomeKind.gain),
        ('Upgrades 3 random cards', OutcomeKind.gain),
      ],
    );
    expect(parts(const EncounterChoice(label: '', gold: 80, lives: 2)), [
      ('+80 gold', OutcomeKind.gold),
      ('+2 lives', OutcomeKind.gain),
    ]);
  });

  testWidgets('a choice that needs luck shows both ways it can go', (
    tester,
  ) async {
    await pump(
      tester,
      run: runs[OnMap]!.copyWith(stop: const AtEncounter('whirlpool')),
    );
    final choice = byName('corsair_voyage_choice_0');
    for (final text in [
      '60% chance',
      '3 new cards',
      'Otherwise',
      'You lose 1 random card with all copies',
    ]) {
      expect(
        find.descendant(of: choice, matching: find.text(text)),
        findsOneWidget,
      );
    }
  });

  testWidgets('every encounter fits every size', (tester) async {
    for (final (size, brightness, brand, scale) in looks) {
      for (final encounter in engine.content.encounters) {
        await pump(
          tester,
          run: runs[OnMap]!.copyWith(gold: 0, stop: AtEncounter(encounter.id)),
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: encounter.id);
      }
    }
  });

  Future<void> expectAccessible(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  test('there is a run for every stop', () => expect(runs, hasLength(8)));

  for (final (name, run) in [
    ('the start', null),
    for (final MapEntry(:key, :value) in runs.entries) ('$key', value),
    for (final MapEntry(:key, :value) in survivalRuns(engine).entries)
      ('the $key', value),
  ]) {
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

  testWidgets('what a player has reached fits, too', (tester) async {
    final handle = tester.ensureSemantics();
    for (final (size, brightness, brand, scale) in looks) {
      for (final (run, buttons) in [
        (null, const ['corsair_voyage_survival', 'corsair_voyage_any_leader']),
        (beatenBoss(engine, sea: 1), const <String>[]),
        (beatenBoss(engine), const <String>[]),
      ]) {
        await pump(
          tester,
          run: run,
          progress: muchProgress(engine),
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        await expectAccessible(tester);
        for (final button in buttons) {
          await tap(tester, button);
          await expectAccessible(tester);
        }
      }
    }
    handle.dispose();
  });

  testWidgets('the pages for the deck fit, too', (tester) async {
    final harbor = withRemovable(engine, richAt(AtHarbor));
    final handle = tester.ensureSemantics();
    for (final (size, brightness, brand, scale) in looks) {
      for (final buttons in pagesForDeck(engine, harbor)) {
        await pump(
          tester,
          run: harbor,
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        for (final button in buttons) {
          await tap(tester, button);
          await expectAccessible(tester);
        }
      }
    }
    handle.dispose();
  });
}
