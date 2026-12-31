import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _interval = Duration(milliseconds: 900);

void main() {
  final catalog = buildStarterCatalog();

  TableActive tableOf(TableCubit cubit) => cubit.state as TableActive;

  /// A match against the bot, at the first turn of the player.
  Future<TableCubit> start({Duration interval = _interval}) async {
    final cubit = TableCubit(catalog: catalog, opponentStepInterval: interval);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
    );
    for (var i = 0; i < 4 && !tableOf(cubit).isViewerMainPhase; i++) {
      final prompt = tableOf(cubit).projectedState.pendingPrompt;
      if (prompt case VisiblePrompt(prompt: ChooseTurnOrderPrompt())) {
        await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt case VisiblePrompt(prompt: MulliganPrompt())) {
        await cubit.submitAction(const MulliganAction(keepHand: true));
      }
      cubit.skipOpponentSteps();
    }
    expect(tableOf(cubit).isViewerMainPhase, isTrue);
    return cubit;
  }

  Future<void> pump(
    WidgetTester tester,
    TableCubit cubit, {
    bool still = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: still);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('each step of the bot is shown, and ends as without them', (
    tester,
  ) async {
    final direct = await start(interval: Duration.zero);
    addTearDown(direct.close);
    await direct.endTurn();
    final outcome = tableOf(direct).projectedState;

    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit);
    final sequences = <int>[];
    final watch = cubit.stream.listen(
      (state) => sequences.add((state as TableActive).projectedState.sequence),
    );
    addTearDown(watch.cancel);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    expect(tableOf(cubit).opponentActing, isTrue);
    expect(tableOf(cubit).isInteractive, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    // At the top, and for a moment in the middle: the letters, and below them
    // their outline, which keeps them readable on any picture.
    final turn = find.text("Solo Bot's turn");
    expect(turn, findsNWidgets(3));
    final outlines = tester
        .widgetList<Text>(turn)
        .where((text) => text.style?.foreground?.style == .stroke);
    expect(outlines, hasLength(1));
    // What is kept is already the outcome.
    expect(cubit.localReplayRecord!.actions.last.seq, outcome.sequence);

    // Nothing the player does gets between the steps.
    await cubit.endTurn();
    expect(tableOf(cubit).opponentActing, isTrue);

    for (var i = 0; i < 40 && tableOf(cubit).opponentActing; i++) {
      await tester.pump(_interval);
      expect(tester.takeException(), isNull);
    }
    expect(tableOf(cubit).opponentActing, isFalse);
    expect(tableOf(cubit).projectedState.toJson(), outcome.toJson());
    expect(sequences.length, greaterThan(1));
    expect(sequences, [...sequences]..sort());
    await tester.pumpAndSettle();
  });

  testWidgets('the button to skip stays in its place, also in a battle', (
    tester,
  ) async {
    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit);
    final places = <Rect>{};
    var battles = 0;
    var others = 0;
    for (var i = 0; i < 400 && (battles < 3 || others == 0); i++) {
      final active = tableOf(cubit);
      final skip = _key('corsair_skip_opponent');
      if (active.opponentActing) {
        if (skip.evaluate().isNotEmpty) {
          places.add(tester.getRect(skip));
          active.projectedState.battle == null ? others++ : battles++;
        }
      } else if (active.projectedState.pendingPrompt != null) {
        await cubit.submitAction(
          const ResolveLifeTriggerAction(activateTrigger: false),
        );
      } else if (active.projectedState.battle?.step == .block) {
        await cubit.submitAction(const DeclareBlockerAction());
      } else if (active.projectedState.battle?.step == .counter) {
        await cubit.submitAction(const PassCounterStepAction());
      } else if (active.projectedState
          case ProjectedGameState(:final p1, :final p2, turnNumber: > 2)
          when !p1.leader.rested) {
        // The bot answers an attack step by step, too.
        await cubit.submitAction(
          DeclareAttackAction(
            attackerInstanceId: p1.leader.instanceId,
            targetInstanceId: p2.leader.instanceId,
          ),
        );
      } else {
        await cubit.endTurn();
      }
      await tester.pump(_interval ~/ 4);
    }
    expect(battles, greaterThan(0));
    expect(others, greaterThan(0));
    expect(places, hasLength(1));
    cubit.skipOpponentSteps();
    await tester.pumpAndSettle();
  });

  testWidgets('the rest of the steps can be skipped', (tester) async {
    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit);
    expect(_key('corsair_skip_opponent'), findsNothing);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await tester.tap(_key('corsair_skip_opponent'));
    await tester.pumpAndSettle();
    expect(tableOf(cubit).opponentActing, isFalse);
    expect(_key('corsair_skip_opponent'), findsNothing);
    expect(
      tableOf(cubit).projectedState.sequence,
      cubit.localReplayRecord!.actions.last.seq,
    );
  });

  testWidgets('the player can concede while the bot acts', (tester) async {
    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await cubit.submitAction(const ConcedeAction());
    await tester.pumpAndSettle();
    final table = tableOf(cubit);
    expect(table.projectedState.winner, PlayerSeat.p2);
    expect(table.opponentActing, isFalse);
    await tester.pump(_interval * 2);
    expect(tableOf(cubit), table);
  });

  testWidgets('conceding a match that is already lost shows how it ended', (
    tester,
  ) async {
    final cubit = TableCubit(catalog: catalog, opponentStepInterval: _interval);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.submitAction(const ChooseTurnOrderAction(goFirst: false));
    cubit.skipOpponentSteps();
    await cubit.submitAction(const MulliganAction(keepHand: true));
    cubit.skipOpponentSteps();
    // Going second, the player is the first to run out of cards. The other
    // player ends the turn before, so that this is still to be shown.
    bool isLost() {
      final record = cubit.localReplayRecord!;
      return replayToStep(
        catalog,
        record,
        record.actions.length,
      ).valueOrNull!.isGameOver;
    }

    for (var turn = 0; turn < 60 && !isLost(); turn++) {
      cubit.skipOpponentSteps();
      await cubit.endTurn();
    }
    expect(tableOf(cubit).opponentActing, isTrue);
    expect(tableOf(cubit).projectedState.isGameOver, isFalse);

    await cubit.submitAction(const ConcedeAction());
    final table = tableOf(cubit);
    expect(table.opponentActing, isFalse);
    expect(table.projectedState.endReason, EndReason.deckOut);
    expect(table.errorBanner, isNull);
  });

  testWidgets('leaving the table stops the steps', (tester) async {
    final cubit = await start();
    await cubit.endTurn();
    expect(tableOf(cubit).opponentActing, isTrue);
    await cubit.close();
    await tester.pump(_interval * 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a played card is seen to move, and then is in its place', (
    tester,
  ) async {
    final cubit = await start(interval: Duration.zero);
    addTearDown(cubit.close);
    await pump(tester, cubit);
    final ids = tableOf(cubit).legalHints!.playableHandIds;
    final id = tableOf(cubit).bottomBoard.visibleHand!
        .firstWhere(
          (card) =>
              ids.contains(card.instanceId) &&
              catalog.require(card.cardId).type == .character,
        )
        .instanceId;
    double opacity() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: _key('corsair_card_$id'),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    await cubit.submitAction(PlayCardAction(handInstanceId: id));
    await tester.pump();
    expect(opacity(), 0);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });

  testWidgets('only the last turn is announced, on a phone too', (
    tester,
  ) async {
    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpAndSettle();
    Iterable<Text> outlined() => tester
        .widgetList<Text>(find.byType(Text))
        .where((text) => text.style?.foreground?.style == .stroke);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(outlined().single.data, "Solo Bot's turn");
    cubit.skipOpponentSteps();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(outlined().single.data, 'Your turn');
    void isInTheMiddle() {
      final letters = tester.getCenter(find.byWidget(outlined().single));
      final boards = tester.getCenter(_key('corsair_drop_zone'));
      expect(letters, offsetMoreOrLessEquals(boards, epsilon: 1));
      // On a band from one side of the boards to the other.
      final band = tester.getRect(_key('corsair_turn_band'));
      expect(band.center, offsetMoreOrLessEquals(boards, epsilon: 1));
      expect(band.width, tester.getSize(_key('corsair_drop_zone')).width);
    }

    isInTheMiddle();
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(outlined(), isEmpty);

    // On a wide page, the log on top of the boards moves nothing.
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    await tester.pumpAndSettle();
    final boards = tester.getRect(_key('corsair_drop_zone'));
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_key('corsair_action_log_sheet'), findsOneWidget);
    expect(tester.getRect(_key('corsair_drop_zone')), boards);
    isInTheMiddle();
    cubit.skipOpponentSteps();
    await tester.pumpAndSettle();
  });

  testWidgets('a card that is used up is shown in the middle of the boards', (
    tester,
  ) async {
    final cubit = await start();
    addTearDown(cubit.close);
    final before = tableOf(cubit);
    final seat = before.bottomSeat;
    final json = before.projectedState.toJson();
    final board = json[seat.name]! as Map<String, Object?>;
    final hand = [...board['visibleHand']! as List<Object?>];
    final trash = [...board['trash']! as List<Object?>, hand.removeAt(0)];
    final after = before.copyWith(
      projectedState: ProjectedGameState.fromJson({
        ...json,
        'sequence': before.projectedState.sequence + 1,
        seat.name: {
          ...board,
          'visibleHand': hand,
          'handCount': hand.length,
          'trash': trash,
        },
      }),
    );
    final used = before.bottomBoard.visibleHand!.first;
    Widget anchor(TablePlace place, Rect rect) => Positioned.fromRect(
      rect: rect,
      child: EffectAnchor(place: place, child: const SizedBox.expand()),
    );
    Future<void> show(TableActive active) => tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: TableEffects(
          active: active,
          catalog: catalog,
          child: Stack(
            children: [
              anchor(const .boards(), const Rect.fromLTWH(0, 0, 500, 300)),
              anchor(
                .card(used.instanceId),
                const Rect.fromLTWH(0, 400, 60, 84),
              ),
              anchor(.trash(seat), const Rect.fromLTWH(400, 400, 60, 84)),
            ],
          ),
        ),
      ),
    );
    await show(before);
    await tester.pumpAndSettle();
    await show(after);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getCenter(find.byType(BoardCardTile)) -
          tester.getTopLeft(find.byType(TableEffects)),
      offsetMoreOrLessEquals(const Offset(250, 150), epsilon: 1),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BoardCardTile), findsNothing);
  });

  testWidgets('nothing moves for people who do not want it', (tester) async {
    final cubit = await start();
    addTearDown(cubit.close);
    await pump(tester, cubit, still: true);
    await tester.tap(_key('corsair_end_turn'));
    await tester.pump();
    await tester.pump();
    expect(find.text("Solo Bot's turn"), findsOneWidget);
    cubit.skipOpponentSteps();
    await tester.pump();
    await tester.pump();
    // It is written at the top, but does not come up in the middle.
    expect(find.text('Your turn'), findsOneWidget);
  });

  group('tableEffectsBetween', () {
    ProjectedPlayerBoard board(
      PlayerSeat seat, {
      List<String> characters = const [],
      List<String> trash = const [],
      List<String> life = const ['l1', 'l2'],
      List<String>? hand,
      int handCount = 3,
      int deck = 30,
      int energyOnLeader = 0,
    }) => ProjectedPlayerBoard(
      seat: seat,
      leader: CardInstance(
        instanceId: '${seat.name}_leader',
        cardId: 'EX01-001',
        attachedEnergy: energyOnLeader,
      ),
      characters: [
        for (final id in characters)
          CardInstance(instanceId: id, cardId: 'EX01-002'),
      ],
      activeEnergy: 2,
      restedEnergy: 0,
      energyDeck: 8,
      trash: [
        for (final id in trash)
          CardInstance(instanceId: id, cardId: 'EX01-002'),
      ],
      deckCount: deck,
      handCount: hand?.length ?? handCount,
      life: [
        for (final id in life) ProjectedLifeSlot(instanceId: id, faceUp: false),
      ],
      visibleHand: hand == null
          ? null
          : [
              for (final id in hand)
                CardInstance(instanceId: id, cardId: 'EX01-002'),
            ],
    );
    ProjectedGameState game({
      ProjectedPlayerBoard? p1,
      ProjectedPlayerBoard? p2,
      PlayerSeat active = .p1,
      ActiveBattle? battle,
      ProjectedPrompt? prompt,
      int turn = 3,
      PlayerSeat? nextTurnOf,
      List<GameLogEntry> log = const [],
    }) => ProjectedGameState(
      log: log,
      matchId: 'm',
      turnNumber: turn,
      nextTurnOf: nextTurnOf,
      firstPlayer: .p1,
      activePlayer: active,
      phase: .main,
      viewer: .p1,
      sequence: 1,
      p1: p1 ?? board(.p1, hand: ['h1']),
      p2: p2 ?? board(.p2),
      battle: battle,
      pendingPrompt: prompt,
    );
    List<String> between(ProjectedGameState before, ProjectedGameState after) =>
        [
          for (final effect in tableEffectsBetween(before, after))
            switch (effect) {
              CardMoved(:final from, :final to, :final style) =>
                '${from.id}>${to.id} ${style.name}',
              EnergyAttached(:final to) => 'energy>${to.id}',
              EnergyMoved(:final seat, :final move) =>
                '${seat.name} energy ${move.isGain ? '+' : '-'}${move.amount}',
              AttackEnded(:final target, :final landed) =>
                'attack ${target.id} $landed',
              TurnPassed(:final seat, :final another) =>
                '${another ? 'another ' : ''}turn ${seat.name}',
              CardsRevealed(:final cards) => 'revealed $cards',
            },
        ];

    test('finds nothing where nothing happened', () {
      expect(between(game(), game()), isEmpty);
    });

    test('announces each turn, also a second one in a row', () {
      expect(between(game(), game(turn: 4, active: .p2)), ['turn p2']);
      expect(between(game(), game(nextTurnOf: .p1)), isEmpty);
      expect(between(game(nextTurnOf: .p1), game(turn: 4)), [
        'another turn p1',
      ]);
    });

    test('follows the own cards', () {
      expect(
        between(
          game(),
          game(
            p1: board(.p1, hand: ['n1'], characters: ['h1'], deck: 29),
          ),
        ),
        ['card:h1>card:h1 plain', 'deck:p1>card:n1 plain'],
      );
    });

    test('shows a card that is used up large, but not a discard of two', () {
      expect(
        between(
          game(),
          game(
            p1: board(.p1, hand: [], trash: ['h1']),
          ),
        ),
        ['card:h1>trash:p1 shown'],
      );
      expect(
        between(
          game(p1: board(.p1, hand: ['h1', 'h2'])),
          game(
            p1: board(.p1, hand: [], trash: ['h1', 'h2']),
          ),
        ),
        ['card:h1>trash:p1 plain', 'card:h2>trash:p1 plain'],
      );
    });

    test('follows the cards of a hidden hand', () {
      expect(
        between(game(), game(p2: board(.p2, handCount: 2, characters: ['x']))),
        ['hand:p2>card:x plain'],
      );
      expect(between(game(), game(p2: board(.p2, handCount: 4, deck: 29))), [
        'deck:p2>hand:p2 plain',
      ]);
      expect(
        between(
          game(p2: board(.p2, characters: ['x'])),
          game(p2: board(.p2, handCount: 4)),
        ),
        ['card:x>hand:p2 plain'],
      );
    });

    test('shows how an attack ends', () {
      ActiveBattle at(String target) => ActiveBattle(
        attackerInstanceId: 'p1_leader',
        attackerSeat: .p1,
        targetInstanceId: target,
        defenderSeat: .p2,
        step: .counter,
      );
      expect(between(game(battle: at('p2_leader')), game()), [
        'attack card:p2_leader false',
      ]);
      expect(
        between(
          game(battle: at('p2_leader')),
          game(p2: board(.p2, life: ['l2'], handCount: 4)),
        ),
        ['attack card:p2_leader true', 'life:p2>hand:p2 plain'],
      );
      expect(
        between(
          game(
            battle: at('x'),
            p2: board(.p2, characters: ['x']),
          ),
          game(p2: board(.p2, trash: ['x'])),
        ),
        ['attack card:x true', 'card:x>trash:p2 knockedOut'],
      );
    });

    test('shows a blow when it takes Life, even if the battle goes on', () {
      const battle = ActiveBattle(
        attackerInstanceId: 'p1_leader',
        attackerSeat: .p1,
        targetInstanceId: 'p2_leader',
        defenderSeat: .p2,
        step: .counter,
      );
      final hurt = board(.p2, life: ['l2']);
      expect(between(game(battle: battle), game(battle: battle, p2: hurt)), [
        'attack card:p2_leader true',
      ]);
      expect(
        between(
          game(
            battle: battle,
            p2: hurt,
            prompt: const WaitingOnOpponentPrompt(player: .p2),
          ),
          game(p2: hurt),
        ),
        isEmpty,
      );
    });

    test('a Life card comes from Life after its Trigger was decided on', () {
      const battle = ActiveBattle(
        attackerInstanceId: 'p2_leader',
        attackerSeat: .p2,
        targetInstanceId: 'p1_leader',
        defenderSeat: .p1,
        step: .damage,
      );
      final asked = game(
        battle: battle,
        prompt: VisiblePrompt(
          LifeTriggerPrompt(
            player: .p1,
            lifeCard: CardInstance(instanceId: 'l0', cardId: 'EX01-002'),
          ),
        ),
      );
      expect(between(asked, game(p1: board(.p1, hand: ['h1', 'l0']))), [
        'life:p1>card:l0 plain',
      ]);
      expect(
        between(
          asked,
          game(
            p1: board(.p1, hand: ['h1'], trash: ['l0']),
          ),
        ),
        ['life:p1>trash:p1 plain'],
      );
    });

    test('cards come to Life from where they were', () {
      const more = ['l1', 'l2', 'l3'];
      expect(
        between(
          game(),
          game(
            p1: board(.p1, hand: [], life: more),
          ),
        ),
        ['card:h1>life:p1 plain'],
      );
      expect(between(game(), game(p2: board(.p2, handCount: 2, life: more))), [
        'hand:p2>life:p2 plain',
      ]);
      for (final seat in PlayerSeat.values) {
        ProjectedGameState at({
          List<String> characters = const [],
          List<String> trash = const [],
          List<String> life = const ['l1', 'l2'],
          int deck = 30,
        }) {
          final changed = board(
            seat,
            hand: seat == .p1 ? ['h1'] : null,
            characters: characters,
            trash: trash,
            life: life,
            deck: deck,
          );
          return seat == .p1 ? game(p1: changed) : game(p2: changed);
        }

        final name = seat.name;
        expect(between(at(characters: ['x']), at(life: more)), [
          'card:x>life:$name plain',
        ]);
        expect(between(at(trash: ['x']), at(life: more)), [
          'trash:$name>life:$name plain',
        ]);
        expect(between(at(), at(life: more, deck: 29)), [
          'deck:$name>life:$name plain',
        ]);
        // And back under the deck.
        expect(between(at(), at(life: ['l1'], deck: 31)), [
          'life:$name>deck:$name plain',
        ]);
      }
    });

    test('tells Life cards from others that move in the same step', () {
      GameLogEntry entry(
        String type,
        String kind, {
        PlayerSeat actor = .p1,
        List<String> targets = const [],
      }) => GameLogEntry(
        sequence: 1,
        turnNumber: 3,
        actor: actor,
        type: type,
        kind: kind,
        message: 'P1',
        targetInstanceIds: targets,
      );
      final taken = entry('lifeTaken', 'damage');
      final drawn = entry('cardsDrawn', 'draw');
      // The hand has them in the order in which they came.
      final hand = board(.p1, hand: ['h1', 'a', 'b'], life: ['l1'], deck: 29);
      expect(between(game(), game(p1: hand, log: [taken, drawn])), [
        'life:p1>card:a plain',
        'deck:p1>card:b plain',
      ]);
      expect(between(game(), game(p1: hand, log: [drawn, taken])), [
        'deck:p1>card:a plain',
        'life:p1>card:b plain',
      ]);
      final three = board(
        .p1,
        hand: ['h1', 'a', 'b', 'c'],
        life: ['l1'],
        deck: 28,
      );
      expect(between(game(), game(p1: three, log: [drawn, taken, drawn])), [
        'deck:p1>card:a plain',
        'life:p1>card:b plain',
        'deck:p1>card:c plain',
      ]);
      expect(between(game(), game(p1: three, log: [drawn, taken])), [
        'deck:p1>card:a plain',
        'deck:p1>card:b plain',
        'life:p1>card:c plain',
      ]);
      // One goes back to the hand, and one comes to Life from the deck.
      expect(
        between(
          game(p2: board(.p2, characters: ['x'])),
          game(
            p2: board(.p2, handCount: 4, life: ['l1', 'l2', 'l3'], deck: 29),
            log: [
              entry('cardsWent', 'move', actor: .p2, targets: ['x']),
              entry('cardsWent', 'life', actor: .p2),
            ],
          ),
        ),
        containsAll(['card:x>hand:p2 plain', 'deck:p2>life:p2 plain']),
      );
      // A card is discarded while another one is taken from Life.
      expect(
        between(
          game(),
          game(
            p2: board(.p2, trash: ['x'], life: ['l1']),
            log: [
              entry('cardsWent', 'move', actor: .p2, targets: ['x']),
              entry('cardsWent', 'life', actor: .p2),
            ],
          ),
        ),
        ['hand:p2>trash:p2 shown', 'life:p2>hand:p2 plain'],
      );
    });

    test('shows Energy and whose turn it is', () {
      expect(
        between(
          game(active: .p2),
          game(p1: board(.p1, hand: ['h1'], energyOnLeader: 1)),
        ),
        ['energy>card:p1_leader', 'turn p1'],
      );
    });
  });

  test('an attack is a curve from card to card, beside the powers', () {
    const card = Size(195, 272);
    const attacker = Offset(105, 10);
    for (final target in const [
      Offset(105, 305),
      Offset(920, 305),
      Offset(512, 305),
    ]) {
      for (final (from, to) in [
        (attacker & card, target & card),
        (target & card, attacker & card),
      ]) {
        final (:line, :width) = attackLineBetween(from, to);
        final metric = line.computeMetrics().single;
        Offset at(double part) =>
            metric.getTangentForOffset(metric.length * part)!.position;
        expect(from.deflate(40).contains(at(0)), isTrue);
        expect(to.deflate(40).contains(at(1)), isTrue);
        final straight = Offset.lerp(at(0), at(1), 0.5)!;
        expect((at(0.5) - straight).distance, greaterThan(40));
        for (final rect in [from, to]) {
          // The power, in the upper right corner.
          final power = Rect.fromLTRB(
            rect.center.dx + 20,
            rect.top,
            rect.right,
            rect.top + 50,
          ).inflate(width / 2);
          if (target.dx != attacker.dx) continue;
          for (var part = 0.0; part <= 1; part += 0.02) {
            expect(power.contains(at(part)), isFalse);
          }
        }
      }
    }
    // Before the cards have a place, there is nothing to draw.
    expect(
      attackLineBetween(attacker & card, attacker & card).line.computeMetrics(),
      isEmpty,
    );
  });
}
