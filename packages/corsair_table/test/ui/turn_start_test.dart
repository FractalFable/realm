import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/coach_cubit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// A turn starts in the order of the rules, nobody plays before that was seen,
/// and the name of an effect comes before what it does.
void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final bot = SoloBot(catalog);

  GameState next(GameState state) {
    final actor = state.waitsFor!;
    return engine
        .applyAction(state, actor, bot.chooseAction(state, actor))
        .valueOrNull!;
  }

  /// The states before and after [isThere] in a match between two bots.
  (GameState, GameState) stepWhere(
    bool Function(GameState before, GameState after) isThere,
  ) {
    for (var seed = 1; seed < 60; seed++) {
      var state = engine
          .createMatch(
            matchId: 'turns',
            p1Deck: buildStarterDeck(CardColor.values[seed % 6]),
            p2Deck: buildStarterDeck(CardColor.values[(seed + 1) % 6]),
            seed: seed,
          )
          .valueOrNull!;
      for (var i = 0; i < 300 && !state.isGameOver; i++) {
        final after = next(state);
        if (isThere(state, after)) return (state, after);
        state = after;
      }
    }
    fail('No match gets there.');
  }

  late FakeMatchSessionRepository repo;
  late TableCubit cubit;
  TableActive table() => cubit.state as TableActive;

  Future<void> emit(WidgetTester tester, GameState state) async {
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
  }

  Future<void> pumpTable(WidgetTester tester, {bool isStill = false}) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook().withMoments(CardMoment.values, .slam);
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      ),
    );
  }

  Future<void> open(
    WidgetTester tester,
    GameState first, {
    bool isStill = false,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'm');
    await emit(tester, first);
    await pumpTable(tester, isStill: isStill);
    await tester.pumpAndSettle();
  }

  /// Whether the card [id] of the hand has arrived there.
  bool isCardThere(WidgetTester tester, String id) {
    final seen = tester.widgetList<Opacity>(
      find.descendant(
        of: find.byKey(ValueKey('hand_place_$id')),
        matching: find.byType(Opacity),
      ),
    );
    return seen.isNotEmpty && seen.every((part) => part.opacity == 1);
  }

  /// Whether the table shows the card [id] as rested.
  bool isRested(WidgetTester tester, String id) => tester
      .widget<BoardCardTile>(find.byKey(ValueKey('corsair_card_$id')))
      .instance!
      .rested;

  bool isPaintingEnergy(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<EnergyMovePainter>()
      .any((painter) => painter.progress > 0);

  for (final seat in PlayerSeat.values) {
    testWidgets('a turn of ${seat.name} starts one phase after the other', (
      tester,
    ) async {
      final (before, after) = stepWhere(
        (before, after) =>
            before.turnNumber > 4 &&
            before.activePlayer == seat.opponent &&
            after.activePlayer == seat &&
            !after.isGameOver &&
            after.pendingPrompt == null &&
            before.boardOf(seat).leader.rested &&
            after.boardOf(seat).energyDeck < before.boardOf(seat).energyDeck,
      );
      final leader = before.boardOf(seat).leader.instanceId;
      await open(tester, before);
      expect(isRested(tester, leader), isTrue);
      await emit(tester, after);

      final had = {
        for (final card in before.boardOf(seat).hand) card.instanceId,
      };
      final drawn = after
          .boardOf(seat)
          .hand
          .map((card) => card.instanceId)
          .where((id) => !had.contains(id))
          .single;
      int? ready;
      int? there;
      int? energy;
      int? plays;
      for (var at = 0; at < 8000 && plays == null; at += 50) {
        if (!isRested(tester, leader)) ready ??= at;
        if (seat == .p1 && isCardThere(tester, drawn)) there ??= at;
        if (isPaintingEnergy(tester)) energy ??= at;
        if (at > 0 && !table().isTurnStarting) plays = at;
        // Whatever the player tries does nothing.
        if (at == 1000) {
          expect(table().isInteractive, isFalse);
          await cubit.endTurn();
          expect(
            repo.sentMessages.whereType<SubmitMatchActionMessage>(),
            isEmpty,
          );
        }
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ready, greaterThan(1000));
      if (seat == .p1) expect(there, greaterThan(ready!));
      expect(energy, greaterThanOrEqualTo(math.max(ready!, there ?? 0)));
      expect(plays, greaterThan(energy!));
      expect(plays, lessThan(5000));
      await tester.pumpAndSettle();
      expect(table().isInteractive, isTrue);
    });
  }

  final ownTurn = stepWhere(
    (before, after) =>
        before.turnNumber > 4 &&
        before.activePlayer == .p2 &&
        after.activePlayer == .p1 &&
        !after.isGameOver,
  );

  for (final isLate in [false, true]) {
    testWidgets('what the ${isLate ? 'new' : 'old'} turn trashes from a deck '
        'is seen in its place', (tester) async {
      final (before, after) = ownTurn;
      final card = before.p2.deck.first;
      final news = after.log.skip(before.log.length).toList();
      final trashed = GameLogEntry(
        sequence: after.sequence,
        turnNumber: after.turnNumber,
        actor: .p2,
        type: 'cardsMoved',
        message: 'P2 trashed a card.',
        revealedCardIds: [card.cardId],
        targetInstanceIds: [card.instanceId],
      );
      await open(tester, before);
      await emit(
        tester,
        after.copyWith(
          log: [
            ...before.log,
            if (!isLate) trashed,
            ...news,
            if (isLate) trashed,
          ],
          p2: after.p2.copyWith(
            deck: after.p2.deck.skip(1).toList(),
            trash: [...after.p2.trash, card],
          ),
        ),
      );
      int? large;
      int? energy;
      final name = catalog.require(card.cardId).name;
      bool isLarge() => tester
          .widgetList<BoardCardTile>(find.byType(BoardCardTile))
          .any((tile) => tile.definition.name == name && tile.width! > 200);
      for (var at = 0; at < 12000; at += 50) {
        if (isLarge()) large ??= at;
        if (isPaintingEnergy(tester)) energy ??= at;
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(large, isNotNull);
      expect(energy, isNotNull);
      isLate
          ? expect(large, greaterThan(energy!))
          : expect(energy, greaterThan(large! + 2000));
      expect(table().isInteractive, isTrue);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the coach thinks while the turn starts', (tester) async {
    await open(tester, ownTurn.$1);
    await emit(tester, ownTurn.$2);
    expect(table().isTurnStarting, isTrue);
    const advice = CoachAdvice(
      ideas: [
        CoachIdea(action: EndMainPhaseAction(), move: 'end', chance: 0.5),
      ],
    );
    final says = CoachSays(advice, table().projectedState.sequence);
    expect(says.adviceFor(table()), advice);
    await tester.pumpAndSettle();
  });

  testWidgets('nobody waits where animations are off', (tester) async {
    await open(tester, ownTurn.$1, isStill: true);
    await emit(tester, ownTurn.$2);
    expect(table().isInteractive, isTrue);
  });

  testWidgets('a match that goes on ends the start of the turn', (
    tester,
  ) async {
    await open(tester, ownTurn.$1);
    await emit(tester, ownTurn.$2);
    expect(table().isInteractive, isFalse);
    await emit(tester, next(ownTurn.$2));
    await tester.pump(const Duration(milliseconds: 1800));
    expect(table().isTurnStarting, isFalse);
  });

  testWidgets('a table that closes blocks nobody', (tester) async {
    await open(tester, ownTurn.$1);
    await emit(tester, ownTurn.$2);
    expect(table().isInteractive, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(table().isInteractive, isTrue);
  });

  testWidgets('the bot waits until its turn has started', (tester) async {
    const interval = Duration(milliseconds: 900);
    cubit = TableCubit(catalog: catalog, opponentStepInterval: interval);
    addTearDown(cubit.close);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
      seed: 3,
    );
    await pumpTable(tester);
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && !table().isViewerMainPhase; i++) {
      final record = cubit.localReplayRecord!;
      final now = replayToStep(
        catalog,
        record,
        record.actions.length,
      ).valueOrNull!;
      await cubit.submitAction(bot.chooseAction(now, .p1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }
    expect(table().isViewerMainPhase, isTrue);
    await cubit.endTurn();
    await tester.pump();
    await tester.pump();
    final sequence = table().projectedState.sequence;
    expect(table().opponentActing, isTrue);
    expect(table().isTurnStarting, isTrue);
    for (var at = 0; table().isTurnStarting; at += 50) {
      expect(at, lessThan(6000));
      expect(table().projectedState.sequence, sequence);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(interval * 2);
    expect(table().projectedState.sequence, greaterThan(sequence));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the name of an effect comes before the card that it draws', (
    tester,
  ) async {
    final (before, after) = stepWhere(
      (before, after) =>
          before.activePlayer == .p1 &&
          before.turnNumber == after.turnNumber &&
          before.battle == null &&
          before.pendingPrompt == null &&
          after.pendingPrompt == null &&
          after.p1.deck.length == before.p1.deck.length - 1 &&
          after.log
              .skip(before.log.length)
              .map((entry) => entry.type)
              .toSet()
              .containsAll({'cardPlayed', 'abilityTriggered'}),
    );
    final had = {for (final card in before.p1.hand) card.instanceId};
    final drawn = after.p1.hand
        .map((card) => card.instanceId)
        .firstWhere((id) => !had.contains(id));
    await open(tester, before);
    await emit(tester, after);
    int? named;
    int? gone;
    int? there;
    for (var at = 0; at < 5000 && there == null; at += 20) {
      final isNaming = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<MomentPainter>()
          .any(
            (painter) => painter.scene.moment == .effect && painter.time >= 0,
          );
      if (isNaming) named ??= at;
      if (named != null && !isNaming) gone ??= at;
      if (isCardThere(tester, drawn)) there = at;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(named, isNotNull);
    expect(there, greaterThanOrEqualTo(gone! + 300));
    await tester.pumpAndSettle();
  });
}
