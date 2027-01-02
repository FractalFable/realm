import 'dart:io';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/coach.dart' show CoachLine;
import 'package:corsair_table/src/ui/energy_row.dart';
import 'package:corsair_table/src/ui/playmat_plan.dart';
import 'package:corsair_table/src/ui/screen/playmat_columns.dart';
import 'package:corsair_table/src/ui/screen/table_edges.dart';
import 'package:corsair_table/src/ui/table_effects.dart' show BattleArrow;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../fake_coach.dart';
import 'table_layout_test.dart' show midGame;

Finder _key(String name) => find.byKey(ValueKey(name));

const _mats = PlayerLook(layout: .playmats);

/// The table with two playmats, which a player can choose instead of the one
/// that is as wide as the page.
void main() {
  final catalog = buildStarterCatalog();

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

  late PlayerLooks looks;

  Future<void> pumpTable(
    WidgetTester tester,
    TableCubit cubit, {
    Size size = const Size(1920, 945),
    PlayerLook look = _mats,
    double textScale = 1,
    Brightness brightness = .light,
    bool isCoached = false,
  }) async {
    final storage = MemoryAppStorage();
    if (isCoached) storage.write('coach', 'on');
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    looks = PlayerLooks(MemoryAppStorage())..look = look;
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
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(
              key: ValueKey(isCoached),
              onBack: () {},
              storage: storage,
              openCoach: isCoached ? (_) => FakeCoach() : null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  /// The middle of an online match, or [state] instead.
  Future<(FakeMatchSessionRepository, TableCubit)> pumpOnline(
    WidgetTester tester, {
    ProjectedGameState? state,
    Size size = const Size(1920, 945),
    PlayerLook look = _mats,
    double textScale = 1,
    Brightness brightness = .light,
  }) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'mats');
    repo.emit(
      MatchSnapshotMessage(
        state: state ?? midGame(catalog, 'mats'),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
        turnClock: const TurnClockDto(seat: .p1, remainingMs: 50000),
      ),
    );
    await pumpTable(
      tester,
      cubit,
      size: size,
      look: look,
      textScale: textScale,
      brightness: brightness,
    );
    return (repo, cubit);
  }

  /// The third turn of a player without an opponent.
  Future<TableCubit> pumpTurn3(
    WidgetTester tester, {
    PlayerLook look = _mats,
  }) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await cubit.submitAction(const MulliganAction(keepHand: true));
    await cubit.endTurn();
    await pumpTable(tester, cubit, look: look);
    return cubit;
  }

  TableActive now(TableCubit cubit) => cubit.state as TableActive;

  /// The power of each side in a battle, and what it waits for.
  GameState battle({required PlayerSeat by, required BattleStep step}) {
    final start = GameEngine(catalog)
        .createMatch(
          matchId: 'mats',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    final [attacker, defender] = by == .p1
        ? [start.p1, start.p2]
        : [start.p2, start.p1];
    return start.copyWith(
      sequence: 50,
      phase: .main,
      turnNumber: 5,
      activePlayer: by,
      clearPrompt: true,
      p1: start.p1.copyWith(hand: start.p1.deck.take(3).toList()),
      battle: ActiveBattle(
        attackerSeat: by,
        attackerInstanceId: attacker.leader.instanceId,
        defenderSeat: by.opponent,
        targetInstanceId: defender.leader.instanceId,
        step: step,
      ),
    );
  }

  test('everything has a place of its own on every mat', () {
    for (final page in const [
      Size(3440, 1300),
      Size(2560, 1300),
      Size(1920, 1080),
      Size(1920, 945),
      Size(1366, 650),
      Size(1280, 720),
      Size(1024, 768),
    ]) {
      for (final places in const [0, 1, 5, 8]) {
        for (final textScale in const [1.0, 1.3]) {
          final reason = '$page, $places places, text x$textScale';
          final plan = PlaymatPlan.fit(
            page,
            textScale: textScale,
            places: places,
          );
          if (plan == null) {
            // Only where eight places really are too many.
            expect(page.width, lessThan(1100), reason: reason);
            expect(places, 8, reason: reason);
            continue;
          }
          expect(
            plan.left + plan.board.width + plan.right,
            closeTo(page.width, 0.01),
            reason: reason,
          );
          expect(plan.board.height * 2, page.height, reason: reason);
          expect(plan.left, greaterThanOrEqualTo(229.9), reason: reason);
          final all = [
            plan.life,
            plan.leader,
            plan.stage,
            plan.deck,
            plan.trash,
            plan.energy,
            plan.energyDeck,
            for (var i = 0; i < places; i++) plan.spot(i),
          ];
          for (final side in [all, all.map(plan.turned).toList()]) {
            for (final (i, place) in side.indexed) {
              expect(
                plan.mat.inflate(0.01).expandToInclude(place),
                plan.mat.inflate(0.01),
                reason: '$reason, $i: $place',
              );
              for (final other in side.skip(i + 1)) {
                expect(
                  place.deflate(0.01).overlaps(other),
                  isFalse,
                  reason: '$reason: $place $other',
                );
              }
            }
          }
          // The Characters of both are next to the line between the mats.
          expect(plan.life.top, lessThan(plan.leader.top));
          expect(
            plan.turned(plan.life).bottom,
            greaterThan(plan.board.height / 2),
          );
        }
      }
    }
  });

  test('a page without room for two mats has none', () {
    for (final page in const [Size(700, 620), Size(840, 700)]) {
      expect(PlaymatPlan.fit(page, textScale: 1, places: 5), isNull);
    }
  });

  // With a coach, the last of these has no room for the mats any more.
  for (final (size, textScale, hasMats) in const [
    (Size(1920, 945), 1.0, true),
    (Size(1366, 650), 1.0, true),
    (Size(1280, 700), 1.3, false),
  ]) {
    testWidgets('the mats end above the edge, below a coach, at $size', (
      tester,
    ) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startSoloBot(
        playerDeck: buildStarterDeck(.red),
        botDeck: buildStarterDeck(.blue),
      );
      await pumpTable(tester, cubit, size: size, textScale: textScale);
      expect(find.byType(PlaymatHandColumn), findsOneWidget);
      await pumpTable(
        tester,
        cubit,
        size: size,
        textScale: textScale,
        isCoached: true,
      );
      final line = tester.getRect(_key('corsair_coach_line'));
      expect(
        find.byType(PlaymatHandColumn),
        hasMats ? findsOneWidget : findsNothing,
      );
      if (!hasMats) return;
      final screen = Offset.zero & size;
      for (final row in find.byType(EnergyRow).evaluate()) {
        final place = tester.getRect(find.byWidget(row.widget));
        expect(screen.expandToInclude(place), screen);
        expect(place.overlaps(line), isFalse);
      }
      final pool = tester.getRect(_key('corsair_energy_pool'));
      final plan = PlaymatPlan.fit(
        size,
        textScale: 1,
        places: 5,
        above: CoachLine.heightFor(1) + 4,
      )!;
      expect(pool.height, lessThanOrEqualTo(plan.energy.height));
    });
  }

  for (final (size, textScale, brightness) in const [
    (Size(1920, 1080), 1.0, Brightness.dark),
    (Size(1920, 945), 1.3, Brightness.light),
    (Size(1366, 650), 1.0, Brightness.light),
    (Size(1280, 720), 1.0, Brightness.dark),
    (Size(1280, 720), 1.3, Brightness.light),
    (Size(1024, 768), 1.0, Brightness.light),
  ]) {
    testWidgets('no card covers another one at $size, text x$textScale', (
      tester,
    ) async {
      await pumpOnline(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
      );
      expect(find.byType(PlaymatHandColumn), findsOneWidget);
      expect(find.byType(PlaymatLogColumn), findsOneWidget);
      final screen = Offset.zero & size;
      final places = [
        for (final id in const [
          'a1',
          'a2',
          'a3',
          'a4',
          'a5',
          'b1',
          'b2',
          'b3',
          'b4',
          'b5',
          'stage', //
        ])
          tester.getRect(_key('corsair_card_$id')),
        for (final pile in const ['deck', 'trash'])
          for (final seat in PlayerSeat.values)
            tester.getRect(_key('corsair_${pile}_${seat.name}')),
        for (final life in _key('corsair_life_column').evaluate())
          tester.getRect(find.byWidget(life.widget)),
        for (final row in find.byType(EnergyRow).evaluate())
          tester.getRect(find.byWidget(row.widget)),
        tester.getRect(_key('corsair_hand_sheet')),
        tester.getRect(find.byType(ActionLogSheet)),
        tester.getRect(_key('corsair_take_all_energy')),
        tester.getRect(_key('corsair_end_turn')),
      ];
      for (final (i, place) in places.indexed) {
        expect(screen.expandToInclude(place), screen, reason: '$i: $place');
        for (final other in places.skip(i + 1)) {
          expect(
            place.deflate(0.01).overlaps(other),
            isFalse,
            reason: '$i: $place $other',
          );
        }
      }
      // The whole hand can be seen, also where a fan goes lower at its sides.
      for (var i = 1; i <= 4; i++) {
        final card = tester.getRect(_key('corsair_hand_h$i'));
        expect(screen.expandToInclude(card), screen);
      }
    });
  }

  testWidgets('the mat of the opponent is turned around', (tester) async {
    await pumpOnline(tester);
    double left(String key) => tester.getRect(_key(key)).left;
    expect(left('corsair_card_a1'), lessThan(left('corsair_card_a5')));
    expect(left('corsair_card_b1'), greaterThan(left('corsair_card_b5')));
    expect(left('corsair_deck_p1'), greaterThan(left('corsair_card_a4')));
    expect(left('corsair_deck_p2'), lessThan(left('corsair_card_b4')));
  });

  for (final (name, size, textScale, look) in const [
    ('as the app comes', Size(1920, 945), 1.0, PlayerLook()),
    ('a phone', Size(390, 844), 1.0, _mats),
    ('a phone on its side', Size(844, 390), 1.0, _mats),
    ('a small window', Size(760, 620), 1.0, _mats),
    ('large text', Size(1920, 945), 2.0, _mats),
  ]) {
    testWidgets('there are no mats: $name', (tester) async {
      await pumpOnline(tester, size: size, textScale: textScale, look: look);
      expect(find.byType(PlaymatHandColumn), findsNothing);
      expect(find.byType(EnergyRow), findsNothing);
      expect(_key('corsair_card_a5'), findsOneWidget);
    });
  }

  testWidgets('who only watches has the usual table', (tester) async {
    final start = battle(by: .p1, step: .counter);
    await pumpOnline(tester, state: projectGameState(start, .spectator));
    expect(find.byType(PlaymatHandColumn), findsNothing);
    expect(_key('corsair_card_${start.p1.leader.instanceId}'), findsOneWidget);
  });

  testWidgets('another layout counts at once, also during a match', (
    tester,
  ) async {
    await pumpOnline(tester, look: const PlayerLook());
    expect(find.byType(TableEdges), findsOneWidget);
    looks.look = looks.look.copyWith(layout: .playmats);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TableEdges), findsNothing);
    expect(find.byType(PlaymatHandColumn), findsOneWidget);
    looks.look = looks.look.copyWith(layout: .wide);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TableEdges), findsOneWidget);
  });

  testWidgets('the Energy of both lies there as cards, and is counted', (
    tester,
  ) async {
    await pumpOnline(tester);
    String numbers(String seat) =>
        tester.widget<Text>(_key('corsair_energy_$seat')).data!;
    expect(numbers('p1'), 'Active 3 · Rested 2 · Given 3');
    expect(numbers('p2'), 'Active 3 · Rested 2 · Given 1');
    for (final row in find.byType(EnergyRow).evaluate()) {
      final cards = find.descendant(
        of: find.byWidget(row.widget),
        matching: find.byType(EnergyCard),
      );
      expect(cards, findsNWidgets(5));
    }
    expect(find.text('Deck 2'), findsNWidgets(2));
  });

  testWidgets('far more Energy than usual stays on its mat', (tester) async {
    await pumpOnline(tester);
    final row = tester.widget<EnergyRow>(find.byType(EnergyRow).first);
    for (final (active, rested) in const [(0, 0), (1, 0), (0, 1), (30, 30)]) {
      final board = row.board;
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: Center(
            child: SizedBox(
              width: 300,
              height: 90,
              child: EnergyRow(
                label: 'Energy',
                board: ProjectedPlayerBoard(
                  seat: board.seat,
                  leader: CardInstance(
                    instanceId: 'leader',
                    cardId: board.leader.cardId,
                  ),
                  characters: const [],
                  activeEnergy: active,
                  restedEnergy: rested,
                  energyDeck: 0,
                  trash: const [],
                  deckCount: 0,
                  handCount: 0,
                  life: const [],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final room = tester.getRect(find.byType(EnergyRow)).inflate(0.01);
      final cards = find.byType(EnergyCard);
      expect(cards, findsNWidgets(active + rested));
      for (final card in cards.evaluate()) {
        final box = card.renderObject! as RenderBox;
        final place = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        expect(room.expandToInclude(place), room);
      }
    }
  });

  testWidgets('Energy is taken from the mat and given to a card', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final before = now(cubit).bottomBoard.activeEnergy;
    expect(before, greaterThan(1));
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final pool = tester.getRect(_key('corsair_energy_pool'));
    await mouse.moveTo(pool.center);
    await mouse.down(pool.center);
    await mouse.up();
    await tester.pumpAndSettle();
    // It has left the mat, and is a pile of cards at the pointer.
    expect(_key('corsair_held_energy_card_0'), findsOneWidget);
    expect(
      tester.widget<Text>(_key('corsair_energy_p1')).data,
      startsWith('Active ${before - 1} · Rested 0'),
    );
    final leader = now(cubit).bottomBoard.leader.instanceId;
    await mouse.moveTo(tester.getCenter(_key('corsair_card_$leader')));
    await tester.pump();
    await mouse.down(tester.getCenter(_key('corsair_card_$leader')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(now(cubit).bottomBoard.leader.attachedEnergy, 1);
    expect(
      tester.widget<Text>(_key('corsair_energy_p1')).data,
      'Active ${before - 1} · Rested 0 · Given 1',
    );

    await tester.tap(_key('corsair_take_all_energy'));
    await tester.pumpAndSettle();
    expect(_key('corsair_held_energy_count'), findsOneWidget);
    expect(_key('corsair_take_all_energy'), findsOneWidget);
    // A right-click puts it back.
    await tester.tapAt(pool.topLeft - const Offset(0, 40), buttons: 2);
    await tester.pumpAndSettle();
    expect(_key('corsair_held_energy_count'), findsNothing);
    expect(now(cubit).bottomBoard.leader.attachedEnergy, 1);
  });

  testWidgets('with the button, Energy is given from beside the mats', (
    tester,
  ) async {
    await pumpTurn3(
      tester,
      look: const PlayerLook(layout: .playmats, energyGiving: .button),
    );
    expect(_key('corsair_energy_pool'), findsNothing);
    expect(find.byType(EnergyRow), findsNWidgets(2));
    final give = tester.getRect(_key('corsair_attach_energy'));
    final log = tester.getRect(find.byType(ActionLogSheet));
    expect(give.left, greaterThanOrEqualTo(log.left));
  });

  testWidgets('a card is carried from the hand to its place on the mat', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final active = now(cubit);
    final card = active.bottomBoard.visibleHand!.firstWhere(
      (card) =>
          active.legalHints!.playableHandIds.contains(card.instanceId) &&
          catalog.require(card.cardId).type == .character,
    );
    final inHand = tester.getRect(_key('corsair_hand_${card.instanceId}'));
    final place = tester.getRect(_key('zone_empty_char_3').last).center;
    final drag = await tester.startGesture(
      inHand.centerLeft + const Offset(14, 0),
      kind: .mouse,
    );
    await drag.moveBy(const Offset(30, -60));
    await drag.moveTo(place);
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(now(cubit).bottomBoard.characterOn(3)?.instanceId, card.instanceId);
    expect(
      tester.getCenter(_key('corsair_card_${card.instanceId}')),
      offsetMoreOrLessEquals(place, epsilon: 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an arrow goes from one mat to the other in a battle', (
    tester,
  ) async {
    final state = battle(by: .p2, step: .counter);
    final (repo, _) = await pumpOnline(
      tester,
      state: projectGameState(state, .p1),
    );
    expect(find.byType(BattleArrow), findsOneWidget);
    expect(find.byType(AttackArrow), findsOneWidget);
    final log = tester.getRect(find.byType(ActionLogSheet));
    // What is asked is below the log, and covers none of it.
    final pass = tester.getRect(_key('corsair_pass_counter'));
    expect(pass.top, greaterThan(log.bottom));
    await tester.tap(_key('corsair_pass_counter'));
    await tester.pump();
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
      isA<PassCounterStepAction>(),
    );
  });

  testWidgets('the log is always open, and L opens a large one', (
    tester,
  ) async {
    await pumpOnline(tester);
    expect(find.byType(ActionLogSheet), findsOneWidget);
    expect(_key('corsair_combat_log'), findsNothing);
    expect(_key('corsair_action_log_close'), findsNothing);
    // The filters leave the room to the log until they are asked for.
    expect(_key('corsair_log_filter_mine'), findsNothing);
    await tester.tap(_key('corsair_log_filters_button'));
    await tester.pumpAndSettle();
    expect(_key('corsair_log_filter_mine'), findsOneWidget);
    await tester.tap(_key('corsair_log_filters_button'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.byType(ActionLogSheet), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('each card of a very large hand can be pointed at', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      size: const Size(1280, 720),
      state: midGame(catalog, 'mats', inHand: 30),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final hand = tester.getRect(_key('corsair_hand_sheet'));
    for (final i in const [1, 15, 30]) {
      final card = _key('corsair_hand_h$i');
      final edge = tester.getTopLeft(_key('hand_place_h$i'));
      await mouse.moveTo(edge + Offset(2, hand.height / 2));
      await tester.pumpAndSettle();
      // The one that is open lies straight, and is seen whole.
      final box = tester.renderObject<RenderBox>(card);
      final shown = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(shown.width, closeTo(box.size.width, 0.01), reason: 'card $i');
      expect(shown.right, lessThanOrEqualTo(hand.right + 0.01));
      expect(math.max(0, shown.left), shown.left);
    }
  });
}
