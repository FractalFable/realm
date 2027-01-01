import 'dart:async';
import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/mode_match.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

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

  PathProgress red() => LearningStore(storage).load()['red'];

  String? unfinished(String slot) =>
      unfinishedModeMatch(storage, slot, catalog: buildDefaultCorsairCatalog());

  TableActive table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>().state
          as TableActive;

  Future<void> concede(WidgetTester tester) async {
    await tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>()
        .concede();
    await tester.pumpAndSettle();
  }

  testWidgets('from the lobby to the first match, and back after a loss', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'corsair_mode_learn_button');
    await tap(tester, 'corsair_learning_choose_red');
    await tap(tester, 'corsair_learning_play');

    expect(table(tester).projectedState.p1.leader.cardId, 'EX01-001');
    expect(table(tester).topHandle, startsWith('Captain Lyra'));
    final board = table(tester).bottomBoard;
    expect(board.deckCount + board.handCount + board.lifeCount, 30);

    await concede(tester);
    expect(red().losses, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    // Once as the outline, and once as the letters.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_match_end_title')),
        matching: find.text('You lost'),
      ),
      findsNWidgets(2),
    );
    expect(find.text('Return to Learning Path'), findsOneWidget);
    await tap(tester, 'corsair_match_end_exit');
    expect(find.text('Not this time'), findsOneWidget);
    expect(find.text('Play the match'), findsOneWidget);
  });

  testWidgets('the bot teaches in lessons', (tester) async {
    LearningStore(storage).save(LearningProgress(pathId: 'red'));
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play_now');
    expect(
      tester.widget<GameTableScreen>(find.byType(GameTableScreen)).lesson,
      LessonHelp.fromTheStart,
    );
    expect(byName('corsair_coach_line'), findsOneWidget);

    await open(tester, at: '/play/solo?seed=42');
    expect(find.byType(GameTableScreen), findsOneWidget);
    expect(byName('corsair_coach_line'), findsNothing);
  });

  testWidgets('an unfinished match goes on, also after a reload', (
    tester,
  ) async {
    LearningStore(storage).save(LearningProgress(pathId: 'red'));
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play');
    final before = table(tester).projectedState;

    await open(tester, at: CorsairRoutes.learnMatch);
    expect(table(tester).projectedState.bottomHand, before.bottomHand);

    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play');
    expect(table(tester).projectedState.bottomHand, before.bottomHand);

    await concede(tester);
    expect(red().losses, 1);
    expect(unfinished('learning'), isNull);
    // Loading the page after the end starts no match that nobody asked for.
    await open(tester, at: CorsairRoutes.learnMatch);
    expect(find.byType(LearningScreen), findsOneWidget);
    expect(red().losses, 1);
  });

  testWidgets('a match without a chosen Leader leads to the choice', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.learnMatch);
    expect(byName('corsair_learning_choose_blue'), findsOneWidget);
  });

  testWidgets('help gives more cards, and a normal solo match stays apart', (
    tester,
  ) async {
    LearningStore(storage).save(
      LearningProgress(pathId: 'red', paths: {'red': PathProgress(losses: 2)}),
    );
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_help');
    await tap(tester, 'corsair_learning_play');
    // The usual hand follows once it is clear who begins, which is by chance.
    expect(
      table(tester).projectedState.bottomHand,
      anyOf(helpCards, helpCards + 5),
    );
    expect(LocalMatchStore(storage).load(.soloBot), isNull);
  });

  testWidgets('a complete deck goes into the saved decks', (tester) async {
    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: 9)},
      ),
    );
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_save_deck');
    expect(find.textContaining('is in your decks'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('new cards during a match leave the match alone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var opened = 0;
    Widget page(String name) => RealmApp(
      title: 'Test',
      branding: defaultCorsairBranding(),
      home: ModeMatchPage(
        open: () {
          opened++;
          return ModeMatchScreen(
            match: ModeMatch(
              name: name,
              slot: 'test',
              catalog: buildDefaultCorsairCatalog(),
              appCatalog: buildDefaultCorsairCatalog(),
              mode: .learning,
              deck: buildStarterDeck(.red),
              opponentDeck: buildStarterDeck(.blue),
              opponentName: 'Rival',
              difficulty: .novice,
              terms: .standard,
            ),
            storage: storage,
            playerHandle: 'You',
            onEnded: (_, {required won}) {},
            onLeave: () {},
            leaveLabel: 'Return',
          );
        },
      ),
    );
    await tester.pumpWidget(page('fight-1'));
    await tester.pumpAndSettle();
    final hand = table(tester).projectedState.bottomHand;
    await tester.pumpWidget(page('fight-2'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(unfinished('test'), 'fight-1');
    expect(table(tester).projectedState.bottomHand, hand);
  });

  testWidgets('a match of other cards does not go on', (tester) async {
    LearningStore(storage).save(LearningProgress(pathId: 'red'));
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play');
    expect(unfinished('learning'), 'red/0/0');
    final cards = buildStarterPackManifest();
    expect(
      unfinishedModeMatch(
        storage,
        'learning',
        catalog: CardCatalog.fromManifest(
          CardPackManifest.fromJson({...cards.toJson(), 'version': 'other'}),
        ),
      ),
      isNull,
    );
  });

  testWidgets('a match counts for the cards that it began with', (
    tester,
  ) async {
    LearningStore(storage).save(LearningProgress(pathId: 'red'));
    final offline = CorsairDependencies.offline(storage: storage);
    final starter = buildStarterPackManifest();
    final ownCards = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'own',
        name: 'Own cards',
        version: starter.version,
        cards: starter.cards,
        learning: buildLearningPaths(),
      ),
    );
    final arrival = Completer<CardCatalog>();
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
        initialLocation: CorsairRoutes.learn,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_learning_play');
    arrival.complete(ownCards);
    await tester.pumpAndSettle();
    await concede(tester);
    expect(red().losses, 1);
    expect(LearningStore(storage, packId: 'own').load()['red'].losses, 0);
  });

  testWidgets('a result counts before the last steps of the bot are shown', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <bool>[];
    final full = buildStarterDeck(.red);
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: defaultCorsairBranding(),
        home: ModeMatchScreen(
          match: ModeMatch(
            name: 'fight-1',
            slot: 'test',
            catalog: buildDefaultCorsairCatalog(),
            appCatalog: buildDefaultCorsairCatalog(),
            mode: .learning,
            // So few cards that the player soon has none to draw, which ends
            // the match when the bot ends its turn.
            deck: DeckList(
              name: 'Small',
              leaderId: full.leaderId,
              mainDeck: [
                for (final entry in full.mainDeck.take(5))
                  DeckEntry(cardId: entry.cardId, count: 4),
              ],
            ),
            opponentDeck: buildStarterDeck(.blue),
            opponentName: 'Rival',
            difficulty: .novice,
            terms: const MatchTerms(
              freeDecks: true,
              p1: SeatTerms(extraCards: 7),
            ),
          ),
          storage: storage,
          playerHandle: 'You',
          onEnded: (_, {required won}) => results.add(won),
          onLeave: () {},
          leaveLabel: 'Return',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cubit = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    // The player gives in to everything.
    for (
      var i = 0;
      i < 100 && !cubit.localOutcome!.projectedState.isGameOver;
      i++
    ) {
      cubit.skipOpponentSteps();
      // Nobody plays before the start of a turn was seen.
      if (table(tester).isTurnStarting) await tester.pumpAndSettle();
      final now = table(tester).projectedState;
      await cubit.submitAction(switch (now.pendingPrompt) {
        VisiblePrompt(prompt: ChooseTurnOrderPrompt()) =>
          const ChooseTurnOrderAction(goFirst: true),
        VisiblePrompt(prompt: MulliganPrompt()) => const MulliganAction(
          keepHand: true,
        ),
        VisiblePrompt(prompt: LifeTriggerPrompt()) =>
          const ResolveLifeTriggerAction(activateTrigger: false),
        _ => switch (now.battle?.step) {
          .block => const DeclareBlockerAction(),
          .counter => const PassCounterStepAction(),
          _ => const EndMainPhaseAction(),
        },
      });
    }
    expect(table(tester).opponentActing, isTrue);
    expect(table(tester).projectedState.isGameOver, isFalse);
    await tester.pump();
    expect(results, [false]);

    // Leaving now, or watching until the end, does not count it again.
    await tester.pump(opponentStepInterval * 30);
    await tester.pumpAndSettle();
    expect(table(tester).projectedState.isGameOver, isTrue);
    expect(results, [false]);
  });

  testWidgets('a mode hears of the end of a match once', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <bool>[];
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: defaultCorsairBranding(),
        home: ModeMatchScreen(
          match: ModeMatch(
            name: 'fight-1',
            slot: 'test',
            catalog: buildDefaultCorsairCatalog(),
            appCatalog: buildDefaultCorsairCatalog(),
            mode: .learning,
            deck: buildStarterDeck(.red),
            opponentDeck: buildStarterDeck(.blue),
            opponentName: 'Rival',
            difficulty: .novice,
            terms: .standard,
          ),
          storage: storage,
          playerHandle: 'You',
          onEnded: (_, {required won}) => results.add(won),
          onLeave: () {},
          leaveLabel: 'Return',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(unfinished('test'), isNotNull);
    await concede(tester);
    final cubit = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    final end = cubit.state as TableActive;
    expect(end.projectedState.isGameOver, isTrue);
    // The table tells about the ended match again, as when a hint closes.
    cubit
      ..emit(const TableIdle())
      ..emit(end);
    await tester.pumpAndSettle();
    expect(results, [false]);
    // Watching it again reaches the end, too.
    final record = cubit.localReplayRecord!;
    await cubit.loadReplay(record: record, initialStep: record.actions.length);
    // Its review runs in isolates, which a test with a fake clock never hears of.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('corsair_review_panel')), findsOneWidget);
    expect((cubit.state as TableActive).mode, TableMode.replay);
    expect((cubit.state as TableActive).projectedState.isGameOver, isTrue);
    expect(results, [false]);
  });

  testWidgets('a card with a picture shows only that, and opens', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.learn);
    expect(find.byType(CorsairCardTile), findsNothing);
    final frame = find.byType(CorsairCardFrame).first;
    final card = tester.widget<CorsairCardFrame>(frame).card;
    final pictures = CardPicturesScope.maybeOf(tester.element(frame))!;
    final number = CardPictures.numberOf(card);
    await tester.runAsync(() => pictures.add(number, base64Decode(_onePixel)));
    await tester.pumpAndSettle();

    final tile = find.byType(CorsairCardTile);
    final size = tester.getSize(tile);
    expect(size.width / size.height, closeTo(cardAspectRatio, 0.001));
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(CardDetailSheet), findsOneWidget);
  });
}

extension on ProjectedGameState {
  int get bottomHand => p1.handCount;
}
