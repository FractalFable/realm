import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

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
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(onBack: onBack),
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
      expect(find.text('Turn 1'), findsOneWidget);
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
      expect(find.text('Turn 3'), findsOneWidget);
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
    expect(find.text('Online'), findsOneWidget);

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
          for (final board in _key(
            'corsair_toggle_opponent_board',
          ).evaluate()) {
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

  testWidgets(
    'collapses opponent zone and opens bottom hand sheet on compact width',
    (tester) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startGoldfish(playerDeck: redDeck);

      await pumpTable(tester, cubit, size: const Size(390, 844));
      expect(_key('corsair_hand_sheet'), findsNothing);
      expect(_key('corsair_hand_sheet_toggle'), findsOneWidget);
      expect(_key('corsair_opponent_collapsed_summary'), findsNothing);

      // Collapse opponent board.
      await tapKey(tester, 'corsair_toggle_opponent_board');
      expect(_key('corsair_opponent_collapsed_summary'), findsOneWidget);

      // Expand opponent board again.
      await tapKey(tester, 'corsair_toggle_opponent_board');
      expect(_key('corsair_opponent_collapsed_summary'), findsNothing);

      // Answer setup prompts so the opening hand is dealt.
      if (_key('corsair_go_first').evaluate().isNotEmpty) {
        await tapKey(tester, 'corsair_go_first');
      }
      if (_key('corsair_keep_hand').evaluate().isNotEmpty) {
        await tapKey(tester, 'corsair_keep_hand');
      }

      // Open bottom hand sheet and select a card.
      await tapKey(tester, 'corsair_hand_sheet_toggle');
      expect(_key('corsair_hand_sheet'), findsOneWidget);
      final firstHandCard =
          (cubit.state as TableActive).bottomBoard.visibleHand!.first;
      await tapKey(tester, 'corsair_hand_${firstHandCard.instanceId}');
      expect(
        (cubit.state as TableActive).selectedHandInstanceId,
        firstHandCard.instanceId,
      );

      // Close bottom hand sheet.
      await tapKey(tester, 'corsair_hand_sheet_toggle');
      expect(_key('corsair_hand_sheet'), findsNothing);
    },
  );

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
            matching: find.text('2x Attack'),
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
      'shows blocker power and granted blockers, dispatches block, and suppresses on Evasive',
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
        expect(
          find.descendant(
            of: _key('corsair_block_p1_blocker'),
            matching: find.text('Block: Shielded Cutlass (2000)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_block_p1_granted'),
            matching: find.text('Block: Dusk Reaver (6000)'),
          ),
          findsOneWidget,
        );

        await tapKey(tester, 'corsair_block_p1_granted');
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

        // Evasive attacker suppresses all blocker buttons while keeping No Block.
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
        expect(_key('corsair_block_p1_blocker'), findsNothing);
        expect(_key('corsair_block_p1_granted'), findsNothing);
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
}
