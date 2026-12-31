import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/energy_moves.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// What is seen when Energy comes out of its deck, or goes back.
void main() {
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);
  final start = engine
      .createMatch(
        matchId: 'energy',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;

  PlayerBoardState board(
    PlayerSeat seat, {
    int active = 3,
    int rested = 2,
    int deck = 5,
  }) => start
      .boardOf(seat)
      .copyWith(activeEnergy: active, restedEnergy: rested, energyDeck: deck);

  GameState table({
    PlayerBoardState? p1,
    PlayerBoardState? p2,
    PlayerSeat turn = .p1,
  }) => start.copyWith(
    phase: .main,
    turnNumber: 5,
    activePlayer: turn,
    clearPrompt: true,
    p1: p1 ?? board(.p1),
    p2: p2 ?? board(.p2),
  );

  List<EnergyMoved> between(
    GameState before,
    GameState after,
    PlayerSeat viewer,
  ) => tableEffectsBetween(
    projectGameState(before, .values.byName(viewer.name)),
    projectGameState(after, .values.byName(viewer.name)),
  ).whereType<EnergyMoved>().toList();

  test('both players see what each deck of Energy gives and takes', () {
    final bot = SoloBot(catalog);
    var atTurns = 0;
    for (var match = 0; match < 6; match++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: buildStarterDeck(CardColor.values[match]),
            p2Deck: buildStarterDeck(CardColor.values[5 - match]),
            seed: match,
          )
          .valueOrNull!;
      for (var step = 0; step < 400 && !state.isGameOver; step++) {
        final actor =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final next = engine
            .applyAction(state, actor, bot.chooseAction(state, actor))
            .valueOrNull!;
        for (final viewer in PlayerSeat.values) {
          final seen = {
            for (final EnergyMoved(:seat, :move) in between(
              state,
              next,
              viewer,
            ))
              seat: move.isGain ? move.amount : -move.amount,
          };
          expect(seen, {
            for (final seat in PlayerSeat.values)
              if (state.boardOf(seat).energyDeck - next.boardOf(seat).energyDeck
                  case final gained when gained != 0)
                seat: gained,
          });
          if (state.activePlayer != next.activePlayer && seen.isNotEmpty) {
            atTurns++;
          }
        }
        state = next;
      }
    }
    expect(atTurns, greaterThan(20));
  });

  test('tells active Energy from rested', () {
    EnergyMove move(PlayerBoardState after) =>
        between(table(), table(p1: after), .p1).single.move;
    final ramp = move(board(.p1, rested: 3, deck: 4));
    expect((ramp.isGain, ramp.amount, ramp.isRested), (true, 1, true));
    expect(ramp.left, 4);
    expect(move(board(.p1, active: 5, deck: 3)).isRested, isFalse);
    final back = move(board(.p1, rested: 0, deck: 7));
    expect((back.isGain, back.amount, back.isRested), (false, 2, true));
    expect(move(board(.p1, active: 2, deck: 6)).isRested, isFalse);
    // It was only used, or put beside the cards.
    expect(
      between(table(), table(p1: board(.p1, active: 0, rested: 5)), .p1),
      isEmpty,
    );
  });

  late FakeMatchSessionRepository repo;
  var sequence = 0;

  Future<void> emit(WidgetTester tester, GameState state) async {
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          state.copyWith(sequence: 100 + sequence++),
          .p1,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  Future<void> show(
    WidgetTester tester, {
    PlayerLook look = const PlayerLook(),
    Size size = const Size(1920, 1080),
    bool isStill = false,
    Brightness brightness = .light,
    int brand = 0xFF00695C,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage())..look = look;
    addTearDown(looks.dispose);
    await cubit.joinOnlineMatch(matchId: 'energy');
    await emit(tester, table());
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: brand),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<EnergyMovePainter> shown(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ))
      if (paint.painter case final EnergyMovePainter painter) painter,
  ];

  for (final style in EnergyMoveStyle.values) {
    for (final (size, giving, brightness, brand) in const [
      (Size(1920, 1080), EnergyGiving.boom, Brightness.dark, 0xFF6B2D5C),
      (Size(1366, 650), EnergyGiving.chest, Brightness.light, 0xFF00695C),
      (Size(1280, 720), EnergyGiving.button, Brightness.dark, 0xFF00695C),
      (Size(390, 844), EnergyGiving.fruit, Brightness.light, 0xFF6B2D5C),
      (Size(667, 375), EnergyGiving.boom, Brightness.dark, 0xFF6B2D5C),
      (Size(280, 600), EnergyGiving.button, Brightness.light, 0xFF00695C),
    ]) {
      testWidgets('${style.name} shows every move at $size', (tester) async {
        await show(
          tester,
          look: PlayerLook(energyMoves: style, energyGiving: giving),
          size: size,
          brightness: brightness,
          brand: brand,
        );
        for (final seat in PlayerSeat.values) {
          for (final deck in [4, 3, 0, 5, 6, 10]) {
            final after = board(seat, active: 10 - deck, rested: 0, deck: deck);
            await emit(
              tester,
              seat == .p1 ? table(p1: after) : table(p2: after),
            );
            final painter = shown(tester).single;
            expect(painter.style, style);
            expect(painter.places.isMine, seat == .p1);
            expect(painter.total, 10 - deck);
            expect(painter.move.left, deck);
            // On its own side of the table.
            expect(
              painter.places.side.center.dy,
              seat == .p1
                  ? greaterThan(size.height * 0.4)
                  : lessThan(size.height * 0.6),
            );
            // The picture that is really there, also with a pool beside it.
            final isWide = size.width >= 1280;
            if (isWide && giving.hasPool) {
              expect(
                painter.places.picture,
                tester.getRect(
                  find.byWidgetPredicate(
                    (widget) =>
                        widget is EffectAnchor &&
                        widget.place == TablePlace.energyArt(seat),
                  ),
                ),
              );
            }
            for (var i = 0; i < 24; i++) {
              await tester.pump(const Duration(milliseconds: 100));
              expect(tester.takeException(), isNull);
            }
            expect(shown(tester), isEmpty);
          }
          await emit(tester, table());
          await tester.pumpAndSettle();
        }
      });
    }
  }

  testWidgets('new Energy of a turn waits for its words', (tester) async {
    await show(tester);
    await emit(
      tester,
      table(turn: .p2, p2: board(.p2, active: 7, rested: 0, deck: 3)),
    );
    await tester.pump(const Duration(milliseconds: 1000));
    expect(shown(tester).single.progress, 0);
    await tester.pump(const Duration(milliseconds: 600));
    expect(shown(tester).single.progress, greaterThan(0));
    await tester.pumpAndSettle();
    expect(shown(tester), isEmpty);
  });

  testWidgets('the next move takes the place of the last one', (tester) async {
    await show(tester);
    await emit(tester, table(p1: board(.p1, rested: 1, deck: 6)));
    await tester.pump(const Duration(milliseconds: 300));
    await emit(tester, table(p1: board(.p1, rested: 3, deck: 4)));
    expect(shown(tester).single.move.isGain, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    // That of the other player is beside it.
    await emit(
      tester,
      table(p1: board(.p1, rested: 3, deck: 4), p2: board(.p2, deck: 4)),
    );
    expect(shown(tester), hasLength(2));
    await tester.pumpAndSettle();
  });

  testWidgets('the number is true after some of it was used', (tester) async {
    await show(tester);
    await emit(tester, table(p1: board(.p1, active: 5, deck: 3)));
    await tester.pump(const Duration(milliseconds: 300));
    expect((shown(tester).single.active, shown(tester).single.total), (5, 7));
    await emit(tester, table(p1: board(.p1, active: 0, rested: 7, deck: 3)));
    await tester.pump(const Duration(milliseconds: 100));
    expect((shown(tester).single.active, shown(tester).single.total), (0, 7));
    await tester.pumpAndSettle();
  });

  testWidgets('the pool can be used below what is shown', (tester) async {
    for (final style in EnergyMoveStyle.values) {
      await show(tester, look: PlayerLook(energyMoves: style));
      await emit(tester, table(p1: board(.p1, active: 5, deck: 3)));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const ValueKey('corsair_energy_pool')));
      await tester.pump();
      final count = find.byKey(const ValueKey('corsair_energy_pool_count'));
      expect(tester.widget<Text>(count).data, '4/7');
      expect(shown(tester), hasLength(1));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('nothing moves for who does not want that', (tester) async {
    await show(tester, isStill: true);
    await emit(tester, table(p1: board(.p1, rested: 3, deck: 4)));
    expect(shown(tester), isEmpty);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the player chooses one and sees it, ${brightness.name}', (
      tester,
    ) async {
      final looks = PlayerLooks(MemoryAppStorage());
      addTearDown(looks.dispose);
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: brightness,
          home: RealmPage(
            child: EnergyMoveOptions(looks: looks, label: 'Spark'),
          ),
        ),
      );
      for (final style in EnergyMoveStyle.values.reversed) {
        await tester.tap(
          find.byKey(ValueKey('corsair_energy_moves_${style.name}')),
        );
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }
        expect(looks.look.energyMoves, style);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Spark'), findsOneWidget);
    });
  }
}
