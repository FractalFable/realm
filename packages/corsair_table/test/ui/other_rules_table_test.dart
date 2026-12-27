import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// The table with an invented game that has rules of its own.
void main() {
  final catalog = buildDefaultCorsairCatalog(customPack: lanternPack());
  final [lights, shades] = catalog.starterDecks;

  GameState newMatch(int seed) => (GameEngine(catalog).createMatch(
    matchId: 'm',
    p1Deck: lights.deck,
    p2Deck: shades.deck,
    seed: seed,
  ) as EngineOk<GameState>).value;

  /// Puts down cards if there are too many in hand at the end of the turn.
  Future<void> putDownCards(TableCubit cubit) async {
    if ((cubit.state as TableActive).projectedState.pendingPrompt == null) {
      return;
    }
    final record = cubit.localReplayRecord!;
    final state = (replayToStep(
      catalog,
      record,
      record.actions.length,
    ) as EngineOk<GameState>).value;
    await cubit.submitAction(SoloBot(catalog).chooseAction(state, .p1));
  }

  Future<void> endPhase(TableCubit cubit) async {
    await cubit.endTurn();
    await putDownCards(cubit);
  }

  test('online, the hints are what the engine allows', () {
    final engine = GameEngine(catalog);
    final phases = <String?>{};
    for (var seed = 1; seed <= 3; seed++) {
      var state = newMatch(seed);
      while (!state.isGameOver) {
        for (final seat in PlayerSeat.values) {
          expect(
            TableLegalHints.fromProjectedState(
              projectGameState(state, seat == .p1 ? .p1 : .p2),
              catalog,
            ),
            TableLegalHints.fromLegalActions(engine.legalActions(state, seat)),
            reason: 'seed $seed, turn ${state.turnNumber}, ${state.turnPoint}',
          );
        }
        phases.add(state.turnPoint?.id);
        final actor = state.pendingPrompt?.player ?? state.activePlayer;
        state = (engine.applyAction(
          state,
          actor,
          SoloBot(catalog).chooseAction(state, actor),
        ) as EngineOk<GameState>).value;
      }
    }
    expect(phases, containsAll(['plans', 'clash', 'regroup']));
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('it follows the phases of a turn ($size)', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startGoldfish(playerDeck: lights.deck, seed: 4);
      TableActive table() => cubit.state as TableActive;
      // Until a turn of the player in which attacks are allowed.
      while (table().projectedState.turnNumber < 2) {
        await endPhase(cubit);
      }

      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapEnd(String label) async {
        expect(
          find.descendant(
            of: _key('corsair_end_turn'),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(_key('corsair_end_turn'));
        await tester.tap(_key('corsair_end_turn'));
        await tester.pumpAndSettle();
      }

      // Three places for Characters on each side, and no Energy on cards.
      expect(find.byType(EmptySlot), findsNWidgets(2 * (3 + 1)));
      expect(_key('corsair_attach_energy'), findsNothing);
      expect(find.text('Plans'), findsOneWidget);
      expect(
        find.text(
          'Your Plans Phase — tap a hand card to play, or tap a card in play '
          'to use its ability.',
        ),
        findsOneWidget,
      );
      expect(table().legalHints!.attackTargetsByAttacker, isEmpty);
      expect(table().legalHints!.playableHandIds, isNotEmpty);

      // It uses the words of this game.
      expect(find.text('Wick'), findsNWidgets(2));
      expect(find.textContaining('Ashes'), findsNWidgets(2));
      expect(find.textContaining('Oil '), findsNWidgets(2));
      expect(find.bySemanticsLabel('Empty Ally 1 slot'), findsNWidgets(2));
      expect(
        find.textContaining(RegExp(r'\b(Life|Trash|Energy|Characters?)\b')),
        findsNothing,
      );

      await tapEnd('End Plans');
      expect(find.text('Clash'), findsOneWidget);
      expect(
        find.text('Your Clash Phase — tap a ready card to attack.'),
        findsOneWidget,
      );
      expect(table().legalHints!.playableHandIds, isEmpty);
      final own = table().bottomBoard;
      cubit.selectHandCard(own.visibleHand!.first.instanceId);
      await tester.pumpAndSettle();
      expect(_key('corsair_play_card'), findsNothing);

      cubit.selectAttacker(own.leader.instanceId);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('tap opponent Leader or a rested or ready'),
        findsOneWidget,
      );
      final life = table().topBoard.life.length;
      await cubit.tapBoardTarget(table().topBoard.leader.instanceId);
      await tester.pumpAndSettle();
      expect(table().errorBanner, isNull);
      expect(table().projectedState.log, isNotEmpty);
      expect(table().topBoard.life.length, lessThanOrEqualTo(life));

      final turn = table().projectedState.turnNumber;
      await tapEnd('End Clash');
      expect(find.text('regroup'), findsOneWidget);
      await tapEnd('End Turn');
      await putDownCards(cubit);
      await tester.pumpAndSettle();
      expect(table().projectedState.turnNumber, greaterThan(turn));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a full board does not ask which Character to replace', (
    tester,
  ) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: lights.deck, seed: 4);
    TableActive table() => cubit.state as TableActive;
    CardInstance? inHand() {
      final active = table();
      return active.bottomBoard.visibleHand!
          .where(
            (c) =>
                active.projectedState.effectiveCost(c, catalog) <=
                active.bottomBoard.activeEnergy,
          )
          .firstOrNull;
    }

    while (table().bottomBoard.characters.length < 3) {
      final card = table().allows(.play, catalog) ? inHand() : null;
      await (card == null
          ? endPhase(cubit)
          : cubit.submitAction(
              PlayCardAction(handInstanceId: card.instanceId),
            ));
    }
    while (!table().allows(.play, catalog) || inHand() == null) {
      await endPhase(cubit);
    }
    expect(table().legalHints!.playableHandIds, isEmpty);
    cubit.selectHandCard(inHand()!.instanceId);

    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF00695C,
        ),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_play_card'));
    await tester.pumpAndSettle();
    expect(_key('corsair_replace_character_dialog'), findsNothing);
    expect(table().bottomBoard.characters, hasLength(3));
    expect(table().errorBanner, isNotNull);
  });

  test('cards keep a size to read, however many Characters may be there', () {
    expect(TableMetrics.placesFor(allowed: 3, inPlay: 1), 3);
    expect(TableMetrics.placesFor(allowed: 20), 8);
    expect(TableMetrics.placesFor(allowed: 20, inPlay: 9), 10);
    const screen = Size(1280, 800);
    final five = TableMetrics.fit(screen, textScale: 1);
    final eight = TableMetrics.fit(screen, textScale: 1, places: 8);
    expect(five.cardWidth, greaterThanOrEqualTo(eight.cardWidth));
    expect(eight.cardWidth, greaterThanOrEqualTo(54));
  });
}
