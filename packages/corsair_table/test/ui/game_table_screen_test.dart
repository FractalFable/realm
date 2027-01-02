import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// What takes the taps, on a card as well as in the column beside the table.
Finder _pressable(Finder button) => find.descendant(
  of: button,
  matching: find.byType(RealmPressable),
  matchRoot: true,
);

void main() {
  late CardCatalog catalog;
  late DeckList redDeck;
  late DeckList blueDeck;

  setUp(() {
    catalog = buildStarterCatalog();
    redDeck = buildStarterDeck(.red);
    blueDeck = buildStarterDeck(.blue);
  });

  Future<void> pumpTable(
    WidgetTester tester,
    TableCubit cubit, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(1280, 800),
    VoidCallback? onBack,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      withEnergyButton(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: onBack),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> tapKey(WidgetTester tester, String keyName) async {
    final finder = _key(keyName);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'answers setup prompts, attaches Energy, inspects card, and plays a turn',
    (tester) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startGoldfish(playerDeck: redDeck);

      await pumpTable(tester, cubit);

      // Answer Turn Order prompt if P1 won the roll.
      if (_key('corsair_go_first').evaluate().isNotEmpty) {
        await tapKey(tester, 'corsair_go_first');
      }

      // Answer Mulligan prompt.
      expect(_key('corsair_keep_hand'), findsOneWidget);
      expect(_key('corsair_mulligan'), findsOneWidget);
      await tapKey(tester, 'corsair_keep_hand');

      // Now in Turn 1 Main Phase with +1 Energy available.
      expect(find.textContaining('Turn 1 · '), findsOneWidget);
      final active = cubit.state as TableActive;
      expect(active.bottomBoard.activeEnergy, 1);

      // Toggle +1 Energy and tap our Leader to attach it.
      await tapKey(tester, 'corsair_attach_energy');
      await tapKey(
        tester,
        'corsair_card_${active.bottomBoard.leader.instanceId}',
      );
      expect((cubit.state as TableActive).bottomBoard.leader.attachedEnergy, 1);

      // Select a hand card and open Card Inspector.
      final firstHandCard =
          (cubit.state as TableActive).bottomBoard.visibleHand!.first;
      await tapKey(tester, 'corsair_hand_${firstHandCard.instanceId}');
      await tapKey(tester, 'corsair_inspect_card');
      expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
      await tapKey(tester, 'corsair_inspector_close');
      expect(_key('corsair_card_inspector_dialog'), findsNothing);

      // Open Action Log sheet.
      await tapKey(tester, 'corsair_combat_log');
      expect(_key('corsair_action_log_sheet'), findsOneWidget);
      expect(find.text('Action Log'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // End Turn 1 -> Goldfish passes Turn 2 -> Turn 3 starts!
      await tapKey(tester, 'corsair_end_turn');
      expect(find.textContaining('Turn 3 · '), findsOneWidget);
    },
  );

  testWidgets('renders replay scrubber and switches viewer perspective', (
    tester,
  ) async {
    final recorder = TableCubit(catalog: catalog);
    addTearDown(recorder.close);
    await recorder.startGoldfish(playerDeck: redDeck, seed: 11);
    while (recorder.state is TableActive &&
        (recorder.state as TableActive).projectedState.pendingPrompt != null) {
      final prompt =
          ((recorder.state as TableActive).projectedState.pendingPrompt!
                  as VisiblePrompt)
              .prompt;
      if (prompt is ChooseTurnOrderPrompt) {
        await recorder.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt is MulliganPrompt) {
        await recorder.submitAction(const MulliganAction(keepHand: true));
      }
    }
    await recorder.endTurn();
    final record = recorder.localReplayRecord!;

    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.loadReplay(record: record, p1Handle: 'Alpha', p2Handle: 'Beta');

    await pumpTable(tester, cubit);
    expect(_key('corsair_replay_bar'), findsOneWidget);
    expect(find.text('Step 0 / ${record.actions.length}'), findsOneWidget);

    await tapKey(tester, 'corsair_replay_next');
    expect(find.text('Step 1 / ${record.actions.length}'), findsOneWidget);

    await tapKey(tester, 'corsair_replay_end');
    expect(
      find.text('Step ${record.actions.length} / ${record.actions.length}'),
      findsOneWidget,
    );

    await tapKey(tester, 'corsair_replay_viewer_p1');
    expect((cubit.state as TableActive).projectedState.viewer, ViewerRole.p1);

    // A phone on its side still has room for the table.
    tester.view
      ..physicalSize = const Size(844, 390)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpTable(tester, cubit, size: const Size(844, 390));
    expect(tester.takeException(), isNull);
    final room = find.ancestor(
      of: _key('corsair_replay_bar'),
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getSize(room).height, lessThanOrEqualTo(195));
  });

  testWidgets('renders online snapshot, rejection banner, and offline status', (
    tester,
  ) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);

    final engine = GameEngine(catalog);
    final initial = engine
        .createMatch(
          matchId: 'online-1',
          p1Deck: redDeck,
          p2Deck: blueDeck,
          seed: 5,
        )
        .valueOrNull!;

    await cubit.joinOnlineMatch(matchId: 'online-1');
    await pumpTable(tester, cubit, settle: false);
    expect(find.text('Connecting to Match'), findsOneWidget);

    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(initial, .p1),
        p1Handle: 'Skipper',
        p2Handle: 'Navigator',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Opponent Offline'), findsNothing);

    repo.emit(
      const MatchActionRejectedMessage(
        code: .notYourTurn,
        message: 'Action rejected by server.',
        currentSequence: 0,
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('corsair_error_banner'), findsOneWidget);
    expect(find.text('Action rejected by server.'), findsOneWidget);

    repo.emit(const MatchPresenceMessage(seat: .p2, connected: false));
    await tester.pumpAndSettle();
    expect(find.text('Opponent Offline'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.light, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'renders cleanly with accessible contrast & tap targets (${brightness.name}, 0x${seed.toRadixString(16)}, $size)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final cubit = TableCubit(catalog: catalog);
          addTearDown(cubit.close);
          await cubit.startGoldfish(playerDeck: redDeck);

          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
            onBack: () {},
          );

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          // Answer setup prompts and verify Main Phase controls too.
          if (_key('corsair_go_first').evaluate().isNotEmpty) {
            await tapKey(tester, 'corsair_go_first');
          }
          if (_key('corsair_keep_hand').evaluate().isNotEmpty) {
            await tapKey(tester, 'corsair_keep_hand');
          }
          // Back to the top, so that no control is cut off by the edge.
          for (final board in _key('corsair_life_column').evaluate()) {
            Scrollable.of(board).position.jumpTo(0);
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets('the hand is always open on a phone', (tester) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: redDeck);

    await pumpTable(tester, cubit, size: const Size(390, 844));
    expect(_key('corsair_hand_sheet'), findsOneWidget);

    // Answer setup prompts so the opening hand is dealt.
    if (_key('corsair_go_first').evaluate().isNotEmpty) {
      await tapKey(tester, 'corsair_go_first');
    }
    if (_key('corsair_keep_hand').evaluate().isNotEmpty) {
      await tapKey(tester, 'corsair_keep_hand');
    }

    // The hand is open: select a card.
    expect(_key('corsair_hand_sheet'), findsOneWidget);
    final firstHandCard =
        (cubit.state as TableActive).bottomBoard.visibleHand!.first;
    await tapKey(tester, 'corsair_hand_${firstHandCard.instanceId}');
    expect(
      (cubit.state as TableActive).selectedHandInstanceId,
      firstHandCard.instanceId,
    );
  });

  group('battle banner combat HUD', () {
    ProjectedPlayerBoard boardWith(
      ProjectedPlayerBoard base, {
      List<CardInstance>? characters,
      List<ProjectedLifeSlot>? life,
    }) => ProjectedPlayerBoard(
      seat: base.seat,
      leader: base.leader,
      characters: characters ?? base.characters,
      stage: base.stage,
      activeEnergy: base.activeEnergy,
      restedEnergy: base.restedEnergy,
      energyDeck: base.energyDeck,
      trash: base.trash,
      deckCount: base.deckCount,
      handCount: base.handCount,
      life: life ?? base.life,
      visibleHand: base.visibleHand,
    );

    ProjectedGameState baseState(String matchId) {
      final initial = GameEngine(catalog)
          .createMatch(
            matchId: matchId,
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 17,
          )
          .valueOrNull!;
      return projectGameState(initial, .p1);
    }

    testWidgets('it counts by the rules of the game', (tester) async {
      final json = GameRules.builtIn.toJson();
      final rules = GameRules.fromJson({
        ...json,
        'words': const {'counter': 'Parry'},
        'life': const {'amount': 5, 'lose': 'atZero'},
        'combat': {
          ...json['combat']! as Map<String, Object?>,
          'tieHits': false,
        },
      });
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(
        catalog: CardCatalog.fromManifest(catalog.manifest, rules: rules),
        onlineRepository: repo,
      );
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'other-math');
      final base = baseState('other-math');
      var sequence = base.sequence;

      /// An attack for 2 Life with 8000 on a Leader with 5000.
      Future<void> showBattle({required int life, int counter = 0}) async {
        repo.emit(
          MatchSnapshotMessage(
            state: ProjectedGameState(
              matchId: base.matchId,
              turnNumber: 4,
              firstPlayer: base.firstPlayer,
              activePlayer: .p2,
              phase: .main,
              viewer: base.viewer,
              p1: boardWith(
                base.p1,
                life: [
                  for (var i = 0; i < life; i++)
                    ProjectedLifeSlot(instanceId: 'life_$i', faceUp: false),
                ],
              ),
              p2: boardWith(
                base.p2,
                characters: [
                  CardInstance(instanceId: 'titan', cardId: 'EX01-049'),
                ],
              ),
              sequence: ++sequence,
              battle: ActiveBattle(
                attackerSeat: .p2,
                attackerInstanceId: 'titan',
                defenderSeat: .p1,
                targetInstanceId: base.p1.leader.instanceId,
                step: .counter,
                counterPowerBonus: counter,
              ),
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();
      }

      await showBattle(life: 3);
      await pumpTable(tester, cubit);
      expect(find.text('Need +3000 to defend'), findsOneWidget);
      expect(find.text('Pass Parry'), findsOneWidget);
      expect(_key('corsair_battle_lethal_badge'), findsNothing);
      // The last Life is gone, and that is the end here.
      await showBattle(life: 2, counter: 2000);
      expect(find.text('Need +1000 to defend'), findsOneWidget);
      expect(_key('corsair_battle_lethal_badge'), findsOneWidget);
      // A tie does not hit.
      await showBattle(life: 2, counter: 3000);
      expect(find.text('Defending (+0)'), findsOneWidget);
    });

    testWidgets(
      'shows counter math, lethal badge, and printed plus granted keywords',
      (tester) async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'battle-hud-test');

        final base = baseState('battle-hud-test');
        final p2Titan = CardInstance(
          instanceId: 'p2_titan',
          cardId: 'EX01-049',
        );
        final p1Board = boardWith(base.p1, life: const []);
        final p2Board = boardWith(base.p2, characters: [p2Titan]);

        ProjectedGameState battleState({
          required int sequence,
          required int counterBonus,
        }) => ProjectedGameState(
          matchId: base.matchId,
          turnNumber: 4,
          firstPlayer: base.firstPlayer,
          activePlayer: .p2,
          phase: .main,
          viewer: base.viewer,
          p1: p1Board,
          p2: p2Board,
          sequence: sequence,
          battle: ActiveBattle(
            attackerSeat: .p2,
            attackerInstanceId: 'p2_titan',
            defenderSeat: .p1,
            targetInstanceId: p1Board.leader.instanceId,
            step: .counter,
            counterPowerBonus: counterBonus,
          ),
          keywordModifiers: const [
            KeywordModifier(
              targetInstanceId: 'p2_titan',
              keyword: .banish,
              duration: .thisTurn,
              sourceSeat: .p2,
            ),
          ],
        );

        repo.emit(
          MatchSnapshotMessage(
            state: battleState(sequence: base.sequence + 1, counterBonus: 0),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await pumpTable(tester, cubit);

        expect(_key('corsair_battle_banner'), findsOneWidget);
        expect(
          find.descendant(
            of: _key('corsair_battle_outcome_badge'),
            matching: find.text('Need +4000 to defend'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_battle_lethal_badge'),
            matching: find.text('LETHAL'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_battle_kw_doubleAttack'),
            matching: find.text('Double Attack'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_battle_kw_banish'),
            matching: find.text('Banish'),
          ),
          findsOneWidget,
        );
        expect(_key('corsair_battle_kw_evasive'), findsNothing);

        // Tied at 8000 vs 8000 still hits.
        repo.emit(
          MatchSnapshotMessage(
            state: battleState(sequence: base.sequence + 2, counterBonus: 3000),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: _key('corsair_battle_outcome_badge'),
            matching: find.text('Need +1000 to defend'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_battle_counter_badge'),
            matching: find.text('+3000 Counter'),
          ),
          findsOneWidget,
        );

        // Ahead at 9000 vs 8000 defends.
        repo.emit(
          MatchSnapshotMessage(
            state: battleState(sequence: base.sequence + 3, counterBonus: 4000),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: _key('corsair_battle_outcome_badge'),
            matching: find.text('Defending (+1000)'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a tap on a Blocker blocks, and nobody can block an Evasive attacker',
      (tester) async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'battle-block-test');

        final base = baseState('battle-block-test');
        final p1Board = boardWith(
          base.p1,
          characters: [
            CardInstance(instanceId: 'p1_blocker', cardId: 'EX01-010'),
            CardInstance(instanceId: 'p1_granted', cardId: 'EX01-061'),
          ],
          life: const [
            ProjectedLifeSlot(instanceId: 'p1_life_0', faceUp: false),
          ],
        );

        ProjectedGameState blockState({
          required int sequence,
          required bool evasiveAttacker,
        }) => ProjectedGameState(
          matchId: base.matchId,
          turnNumber: 3,
          firstPlayer: base.firstPlayer,
          activePlayer: .p2,
          phase: .main,
          viewer: base.viewer,
          p1: p1Board,
          p2: base.p2,
          sequence: sequence,
          battle: ActiveBattle(
            attackerSeat: .p2,
            attackerInstanceId: base.p2.leader.instanceId,
            defenderSeat: .p1,
            targetInstanceId: p1Board.leader.instanceId,
            step: .block,
          ),
          keywordModifiers: [
            const KeywordModifier(
              targetInstanceId: 'p1_granted',
              keyword: .blocker,
              duration: .untilStartOfNextTurn,
              sourceSeat: .p1,
            ),
            if (evasiveAttacker)
              KeywordModifier(
                targetInstanceId: base.p2.leader.instanceId,
                keyword: .evasive,
                duration: .thisTurn,
                sourceSeat: .p2,
              ),
          ],
        );

        repo.emit(
          MatchSnapshotMessage(
            state: blockState(
              sequence: base.sequence + 1,
              evasiveAttacker: false,
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await pumpTable(tester, cubit);

        expect(_key('corsair_battle_lethal_badge'), findsNothing);
        BoardCardTile tile(String id) =>
            tester.widget(_key('corsair_card_$id'));
        for (final id in ['p1_blocker', 'p1_granted']) {
          expect(tile(id).highlighted, isTrue);
          expect(tile(id).cue, CardCue.block);
        }
        expect(tile(p1Board.leader.instanceId).highlighted, isFalse);

        await tapKey(tester, 'corsair_card_p1_granted');
        expect(repo.sentMessages, hasLength(1));
        final sent = repo.sentMessages.single as SubmitMatchActionMessage;
        expect(
          sent.action,
          isA<DeclareBlockerAction>().having(
            (a) => a.blockerInstanceId,
            'blockerInstanceId',
            'p1_granted',
          ),
        );

        // Nobody can block an Evasive attacker.
        repo.emit(
          MatchSnapshotMessage(
            state: blockState(
              sequence: base.sequence + 2,
              evasiveAttacker: true,
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: _key('corsair_battle_kw_evasive'),
            matching: find.text('Evasive'),
          ),
          findsOneWidget,
        );
        expect(tile('p1_blocker').highlighted, isFalse);
        expect(tile('p1_granted').highlighted, isFalse);
        expect(_key('corsair_no_block'), findsOneWidget);
      },
    );

    for (final (brightness, seed, size, label) in const [
      (Brightness.light, 0xFF6B2D5C, Size(390, 844), 'light compact'),
      (Brightness.dark, 0xFF0B6E4F, Size(1280, 800), 'dark expanded'),
    ]) {
      testWidgets('meets accessibility guidelines ($label)', (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final repo = FakeMatchSessionRepository();
          addTearDown(repo.dispose);
          final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
          addTearDown(cubit.close);
          await cubit.joinOnlineMatch(matchId: 'battle-a11y-$label');

          final base = baseState('battle-a11y-$label');
          final p2Titan = CardInstance(
            instanceId: 'p2_titan',
            cardId: 'EX01-049',
          );
          final p1Board = boardWith(base.p1, life: const []);
          final p2Board = boardWith(base.p2, characters: [p2Titan]);

          ProjectedGameState battleState({
            required int sequence,
            required int counterBonus,
          }) => ProjectedGameState(
            matchId: base.matchId,
            turnNumber: 4,
            firstPlayer: base.firstPlayer,
            activePlayer: .p2,
            phase: .main,
            viewer: base.viewer,
            p1: p1Board,
            p2: p2Board,
            sequence: sequence,
            battle: ActiveBattle(
              attackerSeat: .p2,
              attackerInstanceId: 'p2_titan',
              defenderSeat: .p1,
              targetInstanceId: p1Board.leader.instanceId,
              step: .counter,
              counterPowerBonus: counterBonus,
            ),
            keywordModifiers: const [
              KeywordModifier(
                targetInstanceId: 'p2_titan',
                keyword: .banish,
                duration: .thisTurn,
                sourceSeat: .p2,
              ),
            ],
          );

          repo.emit(
            MatchSnapshotMessage(
              state: battleState(sequence: base.sequence + 1, counterBonus: 0),
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
          );
          await tester.ensureVisible(_key('corsair_battle_banner'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          // Verify Defending (+1000) leafSoft badge contrast as well.
          repo.emit(
            MatchSnapshotMessage(
              state: battleState(
                sequence: base.sequence + 2,
                counterBonus: 4000,
              ),
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: _key('corsair_battle_outcome_badge'),
              matching: find.text('Defending (+1000)'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          semantics.dispose();
        }
      });
    }
  });

  group('board card cost, inspect, and ability actions', () {
    ProjectedPlayerBoard boardWith(
      ProjectedPlayerBoard base, {
      CardInstance? leader,
      List<CardInstance>? characters,
      List<ProjectedLifeSlot>? life,
      int? activeEnergy,
    }) => ProjectedPlayerBoard(
      seat: base.seat,
      leader: leader ?? base.leader,
      characters: characters ?? base.characters,
      stage: base.stage,
      activeEnergy: activeEnergy ?? base.activeEnergy,
      restedEnergy: base.restedEnergy,
      energyDeck: base.energyDeck,
      trash: base.trash,
      deckCount: base.deckCount,
      handCount: base.handCount,
      life: life ?? base.life,
      visibleHand: base.visibleHand,
    );

    ProjectedGameState baseState(String matchId, {CardCatalog? customCatalog}) {
      final activeCatalog = customCatalog ?? catalog;
      final initial = GameEngine(activeCatalog)
          .createMatch(
            matchId: matchId,
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 23,
          )
          .valueOrNull!;
      return projectGameState(initial, .p1);
    }

    testWidgets(
      'shows effective cost on board tiles and inspector without Leader Cost 0',
      (tester) async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'board-cost-test');

        final base = baseState('board-cost-test');
        final printedCost = catalog.require('EX01-049').cost!;
        final p2Char = CardInstance(instanceId: 'p2_char', cardId: 'EX01-049');
        final p1Low = CardInstance(instanceId: 'p1_low', cardId: 'EX01-002');
        final p1Board = boardWith(base.p1, characters: [p1Low]);
        final p2Board = boardWith(base.p2, characters: [p2Char]);

        repo.emit(
          MatchSnapshotMessage(
            state: ProjectedGameState(
              matchId: base.matchId,
              turnNumber: 3,
              firstPlayer: .p1,
              activePlayer: .p1,
              phase: .main,
              viewer: .p1,
              p1: p1Board,
              p2: p2Board,
              sequence: base.sequence + 1,
              costModifiers: const [
                StatModifier(
                  targetInstanceId: 'p2_char',
                  delta: -2,
                  duration: .thisTurn,
                  sourceSeat: .p1,
                ),
                StatModifier(
                  targetInstanceId: 'p1_low',
                  delta: -3,
                  duration: .thisTurn,
                  sourceSeat: .p2,
                ),
              ],
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await pumpTable(tester, cubit);

        final p2Tile = tester.widget<BoardCardTile>(
          _key('corsair_card_p2_char'),
        );
        expect(p2Tile.effectiveCost, printedCost - 2);
        expect(
          find.descendant(
            of: _key('corsair_card_p2_char'),
            matching: find.text('${printedCost - 2}'),
          ),
          findsOneWidget,
        );

        final p1Tile = tester.widget<BoardCardTile>(
          _key('corsair_card_p1_low'),
        );
        expect(p1Tile.effectiveCost, 0);

        await tester.ensureVisible(_key('corsair_card_p2_char'));
        await tester.pumpAndSettle();
        await tester.longPress(_key('corsair_card_p2_char'));
        await tester.pumpAndSettle();
        expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
        expect(find.text('Cost: ${printedCost - 2}'), findsOneWidget);
        await tapKey(tester, 'corsair_inspector_close');

        await tapKey(tester, 'corsair_card_${p1Board.leader.instanceId}');
        await tapKey(tester, 'corsair_inspect_board_card');
        expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
        expect(find.textContaining('Cost:'), findsNothing);
        await tapKey(tester, 'corsair_inspector_close');
      },
    );

    testWidgets('uses the ability of a Stage, and says why it cannot', (
      tester,
    ) async {
      // A Stage that gives rested Energy to one of the player's cards.
      final giver = CardDefinition(
        id: 'TEST-STAGE',
        name: 'Test Harbor',
        type: .stage,
        colors: const {.red},
        cost: 1,
        abilities: const [
          CardAbility(
            id: 'give',
            trigger: .activateMain,
            costs: [RestSelfCost()],
            effects: [
              AttachRestedEnergyEffect(
                target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
                count: 1,
              ),
            ],
          ),
        ],
      );
      final harborCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: catalog.manifest.packId,
          name: catalog.manifest.name,
          version: catalog.manifest.version,
          resourceLabel: 'Mana',
          cards: [...catalog.manifest.cards, giver],
        ),
      );
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: harborCatalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'stage-test');
      final base = baseState('stage-test');
      var sequence = base.sequence;

      void show({bool rested = false, int restedEnergy = 0}) => repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState(
            matchId: base.matchId,
            turnNumber: 3,
            firstPlayer: .p1,
            activePlayer: .p1,
            phase: .main,
            viewer: .p1,
            p1: ProjectedPlayerBoard.fromJson({
              ...base.p1.toJson(),
              'stage': CardInstance(
                instanceId: 'stage',
                cardId: giver.id,
                rested: rested,
              ).toJson(),
              'restedEnergy': restedEnergy,
            }),
            p2: base.p2,
            sequence: ++sequence,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Bravo',
        ),
      );
      Finder hint(String text) => find.descendant(
        of: _key('corsair_selected_status'),
        matching: find.textContaining(text),
      );
      VoidCallback? press() => tester
          .widget<RealmPressable>(
            _pressable(_key('corsair_board_activate_give')),
          )
          .onPressed;

      show(restedEnergy: 1);
      await pumpTable(tester, cubit);
      await tapKey(tester, 'corsair_card_stage');
      expect(hint('Test Harbor (TEST-STAGE)'), findsOneWidget);
      // Nothing speaks against it.
      expect(_key('corsair_status_note'), findsNothing);

      // A Stage never attacks, so a tap on the opponent sends nothing.
      await tapKey(tester, 'corsair_card_${base.p2.leader.instanceId}');
      expect(repo.sentMessages, isEmpty);

      // It takes the place of a chosen attacker, too.
      await tapKey(tester, 'corsair_card_${base.p1.leader.instanceId}');
      await tapKey(tester, 'corsair_card_stage');
      await tapKey(tester, 'corsair_board_activate_give');
      expect(
        (repo.sentMessages.single as SubmitMatchActionMessage).action,
        isA<ActivateAbilityAction>()
            .having((a) => a.sourceInstanceId, 'sourceInstanceId', 'stage')
            .having((a) => a.abilityId, 'abilityId', 'give'),
      );

      // The rules allow it without rested Energy, but it is wasted.
      show();
      await tester.pumpAndSettle();
      await tapKey(tester, 'corsair_card_stage');
      expect(hint('no rested Mana'), findsOneWidget);
      expect(press(), isNotNull);

      show(rested: true, restedEnergy: 1);
      await tester.pumpAndSettle();
      await tapKey(tester, 'corsair_card_stage');
      expect(hint('already rested'), findsOneWidget);
      expect(press(), isNull);
    });

    testWidgets('a card that can attack also says that its ability is wasted', (
      tester,
    ) async {
      final digger = CardDefinition(
        id: 'TEST-DIG',
        name: 'Test Digger',
        type: .character,
        colors: const {.red},
        cost: 1,
        power: 9000,
        abilities: const [
          CardAbility(
            id: 'dig',
            trigger: .activateMain,
            costs: [RestSelfCost()],
            effects: [PlayFromTrashEffect(maxCost: 3)],
          ),
        ],
      );
      final diggers = CardCatalog.fromManifest(
        CardPackManifest(
          packId: catalog.manifest.packId,
          name: catalog.manifest.name,
          version: catalog.manifest.version,
          cards: [...catalog.manifest.cards, digger],
        ),
      );
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: diggers, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'dig-test');
      final base = baseState('dig-test');
      var sequence = base.sequence;
      void show({List<String> trash = const []}) => repo.emit(
        MatchSnapshotMessage(
          state: ProjectedGameState(
            matchId: base.matchId,
            turnNumber: 5,
            firstPlayer: .p1,
            activePlayer: .p1,
            phase: .main,
            viewer: .p1,
            p1: ProjectedPlayerBoard.fromJson({
              ...base.p1.toJson(),
              'characters': [
                CardInstance(
                  instanceId: 'digger',
                  cardId: digger.id,
                  turnPlayed: 1,
                ).toJson(),
              ],
              'trash': [
                for (final id in trash)
                  CardInstance(instanceId: 't_$id', cardId: id).toJson(),
              ],
            }),
            p2: base.p2,
            sequence: ++sequence,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Bravo',
        ),
      );
      final status = _key('corsair_selected_status');
      Finder says(String text) =>
          find.descendant(of: status, matching: find.textContaining(text));

      show();
      await pumpTable(tester, cubit);
      await tapKey(tester, 'corsair_card_digger');
      expect(says('Attack with Test Digger (TEST-DIG)'), findsOneWidget);
      expect(says('Would do nothing now'), findsOneWidget);

      show(trash: [digger.id]);
      await tester.pumpAndSettle();
      await tapKey(tester, 'corsair_card_digger');
      expect(says('Would do nothing now'), findsNothing);
    });

    testWidgets(
      'gates readable Activate Main buttons, shows Used, respects resourceLabel, and updates center hint',
      (tester) async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'board-activate-test');

        final base = baseState('board-activate-test');
        final leaderId = base.p1.leader.instanceId;

        ProjectedGameState redState({
          required int sequence,
          int attachedEnergy = 0,
          bool rested = false,
          Set<String> usedIds = const {},
        }) => ProjectedGameState(
          matchId: base.matchId,
          turnNumber: 3,
          firstPlayer: .p1,
          activePlayer: .p1,
          phase: .main,
          viewer: .p1,
          p1: boardWith(
            base.p1,
            leader: CardInstance(
              instanceId: leaderId,
              cardId: 'EX01-001',
              attachedEnergy: attachedEnergy,
              rested: rested,
              usedOncePerTurnAbilityIds: usedIds,
            ),
            activeEnergy: 1,
          ),
          p2: base.p2,
          sequence: sequence,
        );

        // Attached Energy 0 -> button disabled, ready attack hint shown.
        repo.emit(
          MatchSnapshotMessage(
            state: redState(sequence: base.sequence + 1),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await pumpTable(tester, cubit);
        await tapKey(tester, 'corsair_card_$leaderId');

        expect(
          find.descendant(
            of: _key('corsair_selected_status'),
            matching: find.textContaining(
              'Attack with Captain Vael, Crimson Vanguard (EX01-001)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_board_activate_ex01_001_main'),
            matching: find.text('Activate (Energy x1)'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<RealmPressable>(
                _pressable(_key('corsair_board_activate_ex01_001_main')),
              )
              .onPressed,
          isNull,
        );

        // Attached Energy 1 -> enabled, power updated to 6000, dispatches action.
        repo.emit(
          MatchSnapshotMessage(
            state: redState(sequence: base.sequence + 2, attachedEnergy: 1),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'corsair_card_$leaderId');

        expect(
          tester
              .widget<RealmPressable>(
                _pressable(_key('corsair_board_activate_ex01_001_main')),
              )
              .onPressed,
          isNotNull,
        );
        await tapKey(tester, 'corsair_board_activate_ex01_001_main');
        expect(repo.sentMessages, hasLength(1));
        final sent = repo.sentMessages.single as SubmitMatchActionMessage;
        expect(
          sent.action,
          isA<ActivateAbilityAction>()
              .having((a) => a.sourceInstanceId, 'sourceInstanceId', leaderId)
              .having((a) => a.abilityId, 'abilityId', 'ex01_001_main'),
        );

        // Already used + rested -> shows Used label, disabled, accurate hint.
        repo.emit(
          MatchSnapshotMessage(
            state: redState(
              sequence: base.sequence + 3,
              attachedEnergy: 1,
              rested: true,
              usedIds: const {'ex01_001_main'},
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'corsair_card_$leaderId');

        expect(
          find.descendant(
            of: _key('corsair_board_activate_ex01_001_main'),
            matching: find.text('Activate (Energy x1) · Used'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<RealmPressable>(
                _pressable(_key('corsair_board_activate_ex01_001_main')),
              )
              .onPressed,
          isNull,
        );
        expect(
          find.descendant(
            of: _key('corsair_selected_status'),
            matching: _key('corsair_status_note'),
          ),
          findsOneWidget,
        );

        // Yellow Leader EX01-071 requires RestEnergyCost(1) + TakeLifeCost(1).
        ProjectedGameState yellowState({
          required int sequence,
          required List<ProjectedLifeSlot> life,
        }) => ProjectedGameState(
          matchId: base.matchId,
          turnNumber: 3,
          firstPlayer: .p1,
          activePlayer: .p1,
          phase: .main,
          viewer: .p1,
          p1: boardWith(
            base.p1,
            leader: CardInstance(instanceId: leaderId, cardId: 'EX01-071'),
            activeEnergy: 1,
            life: life,
          ),
          p2: base.p2,
          sequence: sequence,
        );

        repo.emit(
          MatchSnapshotMessage(
            state: yellowState(sequence: base.sequence + 4, life: const []),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'corsair_card_$leaderId');

        expect(
          find.descendant(
            of: _key('corsair_board_activate_ex01_071_main'),
            matching: find.text('Activate (Rest 1 Energy, Take 1 Life)'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<RealmPressable>(
                _pressable(_key('corsair_board_activate_ex01_071_main')),
              )
              .onPressed,
          isNull,
        );

        repo.emit(
          MatchSnapshotMessage(
            state: yellowState(
              sequence: base.sequence + 5,
              life: const [
                ProjectedLifeSlot(instanceId: 'p1_life_0', faceUp: false),
              ],
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'corsair_card_$leaderId');

        expect(
          tester
              .widget<RealmPressable>(
                _pressable(_key('corsair_board_activate_ex01_071_main')),
              )
              .onPressed,
          isNotNull,
        );

        // Custom resourceLabel ('Mana') appears in the button label.
        final manaCatalog = CardCatalog.fromManifest(
          CardPackManifest(
            packId: catalog.manifest.packId,
            name: catalog.manifest.name,
            version: catalog.manifest.version,
            resourceLabel: 'Mana',
            cards: catalog.manifest.cards,
          ),
        );
        final manaRepo = FakeMatchSessionRepository();
        addTearDown(manaRepo.dispose);
        final manaCubit = TableCubit(
          catalog: manaCatalog,
          onlineRepository: manaRepo,
        );
        addTearDown(manaCubit.close);
        await manaCubit.joinOnlineMatch(matchId: 'board-mana-test');
        final manaBase = baseState(
          'board-mana-test',
          customCatalog: manaCatalog,
        );
        final manaLeaderId = manaBase.p1.leader.instanceId;
        manaRepo.emit(
          MatchSnapshotMessage(
            state: ProjectedGameState(
              matchId: manaBase.matchId,
              turnNumber: 3,
              firstPlayer: .p1,
              activePlayer: .p1,
              phase: .main,
              viewer: .p1,
              p1: boardWith(
                manaBase.p1,
                leader: CardInstance(
                  instanceId: manaLeaderId,
                  cardId: 'EX01-001',
                ),
              ),
              p2: manaBase.p2,
              sequence: manaBase.sequence + 1,
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Bravo',
          ),
        );
        await pumpTable(tester, manaCubit);
        await tapKey(tester, 'corsair_card_$manaLeaderId');
        expect(
          find.descendant(
            of: _key('corsair_board_activate_ex01_001_main'),
            matching: find.text('Activate (Mana x1)'),
          ),
          findsOneWidget,
        );
      },
    );

    for (final (brightness, seed, size, label) in const [
      (Brightness.light, 0xFF6B2D5C, Size(390, 844), 'light compact'),
      (Brightness.dark, 0xFF0B6E4F, Size(1280, 800), 'dark expanded'),
    ]) {
      testWidgets('meets accessibility guidelines ($label)', (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final repo = FakeMatchSessionRepository();
          addTearDown(repo.dispose);
          final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
          addTearDown(cubit.close);
          await cubit.joinOnlineMatch(matchId: 'board-actions-a11y-$label');

          final base = baseState('board-actions-a11y-$label');
          final leaderId = base.p1.leader.instanceId;

          ProjectedGameState leaderState({
            required int sequence,
            required int attachedEnergy,
          }) => ProjectedGameState(
            matchId: base.matchId,
            turnNumber: 3,
            firstPlayer: .p1,
            activePlayer: .p1,
            phase: .main,
            viewer: .p1,
            p1: boardWith(
              base.p1,
              leader: CardInstance(
                instanceId: leaderId,
                cardId: 'EX01-001',
                attachedEnergy: attachedEnergy,
              ),
            ),
            p2: base.p2,
            sequence: sequence,
          );

          // Disabled Activate button + Inspect button + hint banner.
          repo.emit(
            MatchSnapshotMessage(
              state: leaderState(
                sequence: base.sequence + 1,
                attachedEnergy: 0,
              ),
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
          );
          await tapKey(tester, 'corsair_card_$leaderId');
          // Back to the top, so that no control is cut off by the edge.
          for (final board in _key('corsair_life_column').evaluate()) {
            Scrollable.of(board).position.jumpTo(0);
          }
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          // Enabled Activate button + Inspect button + hint banner.
          repo.emit(
            MatchSnapshotMessage(
              state: leaderState(
                sequence: base.sequence + 2,
                attachedEnergy: 1,
              ),
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await tester.pumpAndSettle();
          await tapKey(tester, 'corsair_card_$leaderId');
          // Back to the top, so that no control is cut off by the edge.
          for (final board in _key('corsair_life_column').evaluate()) {
            Scrollable.of(board).position.jumpTo(0);
          }
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          semantics.dispose();
        }
      });
    }
  });
}
