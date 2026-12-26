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
}
