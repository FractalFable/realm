import 'dart:async';
import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// A picture in the format PNG.
const _onePixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==';

void main() {
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  /// Opens the app as if the page was loaded, with what the device kept.
  Future<void> open(WidgetTester tester, {String? at}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(storage: storage),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
  }

  VoyageRun run() => VoyageStore(storage).load()!;

  TableCubit table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>();

  testWidgets('from the lobby to a fight with a deck and cards of its own', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'corsair_mode_voyage_button');
    await tap(tester, 'corsair_voyage_start_0');
    await tap(tester, 'corsair_voyage_place_0_0');
    await tap(tester, 'corsair_voyage_fight');

    final active = table(tester).state as TableActive;
    final board = active.bottomBoard;
    expect(
      board.deckCount + board.handCount + board.lifeCount,
      voyageStartSize,
    );
    // The first opponent is hurt already: its Leader is a card of this fight.
    expect(active.projectedState.p2.leader.cardId, endsWith('+LESS.2'));

    // Leaving is not losing, and the same fight goes on after a reload.
    await tap(tester, 'corsair_back');
    expect(find.text('Continue Fight'), findsOneWidget);
    expect(run().lives, 3);
    await open(tester, at: CorsairRoutes.voyageFight);
    expect(
      (table(tester).state as TableActive).projectedState.matchId,
      active.projectedState.matchId,
    );

    await table(tester).concede();
    await tester.pumpAndSettle();
    expect(run().lives, 2);
    await tap(tester, 'corsair_back');
    expect(find.text('You have lost to them 1 time'), findsOneWidget);
    expect(find.text('Continue Fight'), findsNothing);
  });

  testWidgets('a card in the news gets large below the mouse, and opens', (
    tester,
  ) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    final run = engine.start(seed: 5, leaderId: leader.id);
    final card = engine.card(run.deck.keys.first);
    final line = '${card.nameWithId} leaves your deck.';
    VoyageStore(storage).save(
      run.copyWith(
        deck: {...run.deck}..remove(card.id),
        stop: AfterEncounter([line]),
      ),
    );
    await open(tester, at: CorsairRoutes.voyage);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final preview = byName('corsair_card_preview');
    expect(preview, findsNothing);
    await mouse.moveTo(tester.getCenter(find.text(line)));
    await tester.pump(CardPreviewHost.delay);
    await tester.pump();
    expect(
      find.descendant(of: preview, matching: find.text(card.nameWithId)),
      findsOneWidget,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(preview, findsNothing);

    await tap(tester, 'corsair_voyage_named_0');
    expect(find.byType(CardDetailSheet), findsOneWidget);
  });

  testWidgets('nothing else shows between the voyage and a fight', (
    tester,
  ) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    VoyageStore(storage)
        .save(engine.sail(engine.start(seed: 5, leaderId: leader.id), 0));
    await open(tester, at: CorsairRoutes.voyage);

    // Frame by frame: a new fight, the way back, and the same fight again.
    Future<void> expectOnly(String button, Finder next) async {
      await tester.tap(byName(button));
      await tester.pump();
      for (var frame = 0; frame < 20; frame++) {
        expect(next, findsOneWidget, reason: 'frame $frame after $button');
        expect(find.text('No Active Match'), findsNothing);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
    }

    final match = byName('corsair_table_menu');
    final voyage = byName('corsair_voyage_fight');
    await expectOnly('corsair_voyage_fight', match);
    await expectOnly('corsair_back', voyage);
    await expectOnly('corsair_voyage_fight', match);

    // The page of a fight that is over leads back to the voyage.
    await table(tester).concede();
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(storage: storage),
        initialLocation: CorsairRoutes.voyageFight,
      ),
    );
    for (var frame = 0; frame < 20; frame++) {
      expect(find.text('No Active Match'), findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(voyage, findsOneWidget);
  });

  testWidgets('a fight that is won brings gold and cards', (tester) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    final before = engine.sail(engine.start(seed: 5, leaderId: leader.id), 0);
    VoyageStore(storage).save(before);
    final fight = engine.fight(before)!;
    await open(tester, at: CorsairRoutes.voyage);
    await tap(tester, 'corsair_voyage_fight');

    // The best bot plays for the player. The deal follows from the voyage.
    final bot = SoloBot(fight.catalog, difficulty: .tactical);
    for (var i = 0; i < 400; i++) {
      final kept = LocalMatchStore(storage, slot: 'voyage').load(.soloBot);
      if (kept == null) {
        break;
      }
      final EngineOk(value: now) = replayToStep(
        fight.catalog,
        kept.record,
        kept.record.actions.length,
      ) as EngineOk<GameState>;
      await table(tester).submitAction(bot.chooseAction(now, .p1));
      await tester.pumpAndSettle();
    }
    final end = table(tester).localOutcome!;
    expect(end.projectedState.winner, PlayerSeat.p1);
    final after = run();
    expect(after.wins, 1);
    expect(after.gold, before.gold + 20 + 3 * end.bottomBoard.lifeCount);

    // The last steps of the bot are shown one by one.
    for (var i = 0; i < 20 && !tester.any(find.text('You won!')); i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    // Once as the outline, and once as the letters.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_match_end_title')),
        matching: find.text('You won!'),
      ),
      findsNWidgets(2),
    );
    expect(find.text('Return to Voyage'), findsOneWidget);
    await tap(tester, 'corsair_match_end_exit');
    expect(find.text('You have won!'), findsOneWidget);
    final card = (after.stop as AtReward).cards.first;
    await tap(tester, 'corsair_voyage_take_$card');
    expect(run().deckSize, voyageStartSize + copiesPerOffer);
  });

  testWidgets('a fight counts even if other cards came in the meantime', (
    tester,
  ) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    VoyageStore(storage)
        .save(engine.sail(engine.start(seed: 5, leaderId: leader.id), 0));
    // Without this Leader, the voyage cannot go on.
    final starter = buildStarterPackManifest();
    final otherCards = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'own',
        name: 'Own cards',
        version: starter.version,
        cards: [...starter.cards.where((card) => card.id != leader.id)],
      ),
    );
    final arrival = Completer<CardCatalog>();
    final offline = CorsairDependencies.offline(storage: storage);
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies(
          storage: storage,
          catalogRepository: FakeCatalogRepository(
            onLoadInitial: () => arrival.future,
          ),
          deckRepository: offline.deckRepository,
          lobbyRepository: offline.lobbyRepository,
          authRepository: offline.authRepository,
          cardListRepository: offline.cardListRepository,
        ),
        initialLocation: CorsairRoutes.voyage,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_voyage_fight');
    arrival.complete(otherCards);
    await tester.pumpAndSettle();
    await table(tester).concede();
    await tester.pumpAndSettle();
    expect(run().lives, 2);
    await tap(tester, 'corsair_back');
    expect(byName('corsair_voyage_start_0'), findsOneWidget);
  });

  testWidgets('the treasures of both sides are in sight during a fight', (
    tester,
  ) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    // In sea 2, each opponent has a treasure. One of the player's is only for
    // the way.
    final run = engine
        .start(seed: 5, leaderId: leader.id)
        .movedTo(sea: 2, row: 0, column: 0, stop: const BeforeFight())
        .copyWith(
          treasures: [
            'compass',
            engine.content.treasures
                .firstWhere((treasure) => !treasure.helpsInFights)
                .id,
          ],
        );
    VoyageStore(storage).save(run);
    final theirs = engine.fight(run)!.opponentTreasures;
    expect(theirs, isNotEmpty);
    await open(tester, at: CorsairRoutes.voyage);
    await tap(tester, 'corsair_voyage_fight');
    // Also after a reload.
    for (var i = 0; i < 2; i++) {
      for (final treasure in theirs) {
        expect(find.textContaining(treasure.text), findsOneWidget);
      }
      expect(find.text('1 treasure'), findsOneWidget);
      await open(tester, at: CorsairRoutes.voyageFight);
    }
  });

  testWidgets('an own picture for a card shows at once', (tester) async {
    final engine = VoyageEngine(buildDefaultCorsairCatalog());
    final leader = engine.startLeaders(5).first;
    final begun = engine.sail(engine.start(seed: 5, leaderId: leader.id), 0);
    VoyageStore(storage).save(begun);
    await open(tester, at: CorsairRoutes.voyage);
    await tap(tester, 'corsair_voyage_deck');
    expect(find.byType(LargeCard), findsNothing);
    final id = begun.deck.keys.first;
    final pictures = CardPicturesScope.maybeOf(
      tester.element(find.byType(CorsairCardFrame).first),
    )!;
    final number = CardPictures.numberOf(engine.card(id));
    await tester.runAsync(() => pictures.add(number, base64Decode(_onePixel)));
    await tester.pumpAndSettle();
    expect(find.byType(LargeCard), findsOneWidget);
    await tester.runAsync(() => pictures.remove(number));
    await tester.pumpAndSettle();
    expect(find.byType(LargeCard), findsNothing);
  });

  testWidgets('upgrades are on the pictures, between fights and in the hand', (
    tester,
  ) async {
    final cards = CardCatalog.merge([
      for (final pack in buildDefaultCorsairCatalog().packs)
        CardPackManifest(
          packId: pack.packId,
          name: pack.name,
          version: pack.version,
          imageBaseUrl: Uri.parse('https://example.com/cards/'),
          cards: [
            for (final card in pack.cards)
              CardDefinition.fromJson({
                ...card.toJson(),
                'imagePath': '${card.id}.webp',
              }),
          ],
        ),
    ]);
    final engine = VoyageEngine(cards);
    final leader = engine.startLeaders(5).first;
    final begun = engine.sail(engine.start(seed: 5, leaderId: leader.id), 0);
    final dear = {
      for (final id in begun.deck.keys)
        if (engine.card(id).cost! > 0) id,
    };
    VoyageStore(storage).save(
      begun.copyWith(
        upgrades: {
          for (final id in dear) id: ['cost'],
        },
      ),
    );
    final offline = CorsairDependencies.offline(storage: storage);
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies(
          storage: storage,
          catalogRepository: FakeCatalogRepository(initialCatalog: cards),
          deckRepository: offline.deckRepository,
          lobbyRepository: offline.lobbyRepository,
          authRepository: offline.authRepository,
          cardListRepository: offline.cardListRepository,
        ),
        initialLocation: CorsairRoutes.voyage,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_voyage_deck');
    final large = find.byWidgetPredicate(
      (widget) =>
          widget is LargeCard &&
          dear.contains(widget.definition.id.split('+').first),
    );
    expect(large, findsNWidgets(dear.length));
    expect(
      find.descendant(of: large, matching: byName('corsair_tile_cost_pill')),
      findsNWidgets(dear.length),
    );
    await tap(tester, 'corsair_voyage_deck_back');
    await tap(tester, 'corsair_voyage_fight');
    final hand = (table(tester).state as TableActive).bottomBoard.visibleHand!;
    final changed = [
      for (final card in hand)
        if (dear.contains(card.cardId.split('+').first)) card,
    ];
    expect(changed, isNotEmpty);
    for (final card in changed) {
      expect(
        find.descendant(
          of: byName('corsair_hand_${card.instanceId}'),
          matching: byName('corsair_tile_cost_pill'),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('without a fight, its address leads to the voyage', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.voyageFight);
    expect(byName('corsair_voyage_start_0'), findsOneWidget);
  });
}
