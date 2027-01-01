import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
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
    Widget? footerExtra,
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
          child: footerExtra == null
              ? const GameTableScreen()
              : Column(
                  children: [
                    const Expanded(child: GameTableScreen()),
                    footerExtra,
                  ],
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startTurn1Main(TableCubit cubit, {int seed = 42}) async {
    await cubit.startGoldfish(playerDeck: redDeck, seed: seed);
    while (cubit.state is TableActive &&
        (cubit.state as TableActive).projectedState.pendingPrompt != null) {
      final prompt =
          ((cubit.state as TableActive).projectedState.pendingPrompt!
                  as VisiblePrompt)
              .prompt;
      if (prompt is ChooseTurnOrderPrompt) {
        await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt is MulliganPrompt) {
        await cubit.submitAction(const MulliganAction(keepHand: true));
      }
    }
  }

  group('pending trigger queue tray', () {
    for (final (brightness, seed, label) in const [
      (Brightness.light, 0xFF6B2D5C, 'light plum'),
      (Brightness.dark, 0xFF0B6E4F, 'dark teal'),
    ]) {
      testWidgets(
        'renders ordered chips, count, and redacts hidden triggers ($label)',
        (tester) async {
          final repo = FakeMatchSessionRepository();
          addTearDown(repo.dispose);
          final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
          addTearDown(cubit.close);
          await cubit.joinOnlineMatch(matchId: 'triggers-test');

          final initial = GameEngine(catalog)
              .createMatch(
                matchId: 'triggers-test',
                p1Deck: redDeck,
                p2Deck: blueDeck,
                seed: 7,
              )
              .valueOrNull!;
          final baseProjected = projectGameState(initial, .p1);
          final p1Leader = baseProjected.p1.leader;
          final p1LeaderName = catalog.require(p1Leader.cardId).name;

          final withTriggers = ProjectedGameState(
            matchId: baseProjected.matchId,
            turnNumber: baseProjected.turnNumber,
            firstPlayer: baseProjected.firstPlayer,
            activePlayer: baseProjected.activePlayer,
            phase: .main,
            viewer: baseProjected.viewer,
            p1: baseProjected.p1,
            p2: baseProjected.p2,
            sequence: baseProjected.sequence + 1,
            pendingTriggers: [
              ProjectedPendingTrigger(
                controller: .p1,
                abilityId: 'leader_swing',
                trigger: .whenAttacking,
                sourceInstanceId: p1Leader.instanceId,
                sourceCardId: p1Leader.cardId,
              ),
              const ProjectedPendingTrigger(
                controller: .p2,
                abilityId: 'hidden',
                trigger: .lifeTrigger,
                sourceCardId: 'SECRET_CARD_ID',
              ),
              const ProjectedPendingTrigger(
                controller: .p2,
                abilityId: 'secret_ability_id',
                trigger: .onPlay,
              ),
            ],
          );

          repo.emit(
            MatchSnapshotMessage(
              state: withTriggers,
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await pumpTable(tester, cubit, brightness: brightness, seed: seed);

          expect(_key('corsair_trigger_queue'), findsOneWidget);
          expect(find.text('Triggers (3)'), findsOneWidget);
          expect(
            find.descendant(
              of: _key('corsair_trigger_chip_0'),
              matching: find.textContaining(
                '$p1LeaderName (EX01-001) · When Attacking',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: _key('corsair_trigger_chip_1'),
              matching: find.textContaining('Hidden trigger'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: _key('corsair_trigger_chip_2'),
              matching: find.textContaining('Hidden trigger'),
            ),
            findsOneWidget,
          );
          expect(find.textContaining('SECRET_CARD_ID'), findsNothing);
          expect(find.textContaining('secret_ability_id'), findsNothing);
        },
      );
    }

    testWidgets('hides trigger queue tray when pendingTriggers is empty', (
      tester,
    ) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await startTurn1Main(cubit);
      await pumpTable(tester, cubit);

      expect(_key('corsair_trigger_queue'), findsNothing);
    });
  });

  group('granted keyword badges', () {
    for (final (brightness, seed, label) in const [
      (Brightness.light, 0xFF6B2D5C, 'light plum'),
      (Brightness.dark, 0xFF0B6E4F, 'dark teal'),
    ]) {
      testWidgets(
        'renders granted keyword modifiers on board cards and inspector '
        '($label)',
        (tester) async {
          final repo = FakeMatchSessionRepository();
          addTearDown(repo.dispose);
          final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
          addTearDown(cubit.close);
          await cubit.joinOnlineMatch(matchId: 'keywords-test');

          final initial = GameEngine(catalog)
              .createMatch(
                matchId: 'keywords-test',
                p1Deck: redDeck,
                p2Deck: blueDeck,
                seed: 3,
              )
              .valueOrNull!;
          final leaderId = initial.p1.leader.instanceId;
          final withGranted = initial.copyWith(
            phase: .main,
            clearPrompt: true,
            keywordModifiers: [
              KeywordModifier(
                targetInstanceId: leaderId,
                keyword: .rush,
                duration: .thisTurn,
                sourceSeat: .p1,
              ),
              KeywordModifier(
                targetInstanceId: leaderId,
                keyword: .evasive,
                duration: .thisTurn,
                sourceSeat: .p1,
              ),
            ],
          );

          repo.emit(
            MatchSnapshotMessage(
              state: projectGameState(withGranted, .p1),
              p1Handle: 'Alpha',
              p2Handle: 'Bravo',
            ),
          );
          await pumpTable(tester, cubit, brightness: brightness, seed: seed);

          final leaderTile = _key('corsair_card_$leaderId');
          expect(
            find.descendant(
              of: leaderTile,
              matching: _key('corsair_granted_keyword_rush'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: leaderTile,
              matching: _key('corsair_granted_keyword_evasive'),
            ),
            findsOneWidget,
          );
          expect(find.text('+RUSH'), findsOneWidget);
          expect(find.text('+EVASIVE'), findsOneWidget);

          await tester.longPress(leaderTile);
          await tester.pumpAndSettle();
          expect(_key('corsair_inspector_granted_rush'), findsOneWidget);
          expect(_key('corsair_inspector_granted_evasive'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'deduplicates printed keywords and avoids compact tile overflow',
      (tester) async {
        final def = catalog.manifest.cards.firstWhere(
          (c) => c.keywords.contains(CardKeyword.blocker),
          orElse: () => CardDefinition(
            id: 'TEST-001',
            name: 'Long Defender Name Here',
            colors: const {.blue},
            type: .character,
            cost: 2,
            power: 3000,
            keywords: const {.blocker},
          ),
        );
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF0B6E4F,
            ),
            brightness: .dark,
            home: RealmPage(
              child: Center(
                child: BoardCardTile(
                  definition: def,
                  words: const GameWords(),
                  grantedKeywords: const {.blocker, .rush},
                  compact: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(_key('corsair_granted_keyword_blocker'), findsNothing);
        expect(_key('corsair_granted_keyword_rush'), findsOneWidget);
        expect(find.textContaining('Blocker'), findsOneWidget);
      },
    );
  });

  group('keyboard shortcuts', () {
    testWidgets(
      'E toggles Energy, Esc cancels, L toggles Action Log, Space ends turn',
      (tester) async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await startTurn1Main(cubit);
        await pumpTable(tester, cubit);

        expect((cubit.state as TableActive).attachingEnergy, isFalse);

        // E enters attach Energy mode.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
        await tester.pumpAndSettle();
        expect((cubit.state as TableActive).attachingEnergy, isTrue);

        // Esc cancels attach Energy mode.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect((cubit.state as TableActive).attachingEnergy, isFalse);

        // L opens and closes Action Log.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.pumpAndSettle();
        expect(_key('corsair_action_log_sheet'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.pumpAndSettle();
        expect(_key('corsair_action_log_sheet'), findsNothing);

        // Space ends Turn 1 -> goldfish passes Turn 2 -> Turn 3 starts.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(find.textContaining('Turn 3 · '), findsOneWidget);
      },
    );

    testWidgets('Space passes Counter step when defending', (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'counter-shortcut');

      final initial = GameEngine(catalog)
          .createMatch(
            matchId: 'counter-shortcut',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 9,
          )
          .valueOrNull!;
      final defending = initial.copyWith(
        phase: .main,
        activePlayer: .p2,
        clearPrompt: true,
        battle: ActiveBattle(
          attackerSeat: .p2,
          attackerInstanceId: initial.p2.leader.instanceId,
          defenderSeat: .p1,
          targetInstanceId: initial.p1.leader.instanceId,
          step: .counter,
        ),
      );

      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(defending, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Bravo',
        ),
      );
      await pumpTable(tester, cubit);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      expect(repo.sentMessages, hasLength(1));
      final sent = repo.sentMessages.single as SubmitMatchActionMessage;
      expect(sent.action, isA<PassCounterStepAction>());
    });

    testWidgets('ArrowLeft, ArrowRight, and P behave safely in replay mode', (
      tester,
    ) async {
      final recorder = TableCubit(catalog: catalog);
      addTearDown(recorder.close);
      await startTurn1Main(recorder, seed: 11);
      await recorder.endTurn();
      final record = recorder.localReplayRecord!;
      expect(record.actions.length, greaterThanOrEqualTo(2));

      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.loadReplay(record: record);
      await pumpTable(tester, cubit);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect((cubit.state as TableActive).replayStep, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect((cubit.state as TableActive).replayStep, 0);

      // P is a safe no-op stub wired in PR 2.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('shortcuts are ignored while a TextField has focus', (
      tester,
    ) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await startTurn1Main(cubit);
      await pumpTable(
        tester,
        cubit,
        footerExtra: const RealmTextField(key: ValueKey('external_input')),
      );

      await tester.tap(_key('external_input'));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      final active = cubit.state as TableActive;
      expect(active.attachingEnergy, isFalse);
      expect(_key('corsair_action_log_sheet'), findsNothing);
      expect(active.projectedState.turnNumber, 1);
    });

    testWidgets('shortcuts help button exposes semantics and opens dialog', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await startTurn1Main(cubit);
        await pumpTable(tester, cubit);

        await tester.tap(_key('corsair_table_menu'));
        await tester.pumpAndSettle();
        final btn = _key('corsair_shortcuts_help');
        expect(btn, findsOneWidget);
        final semFinder = find.ancestor(
          of: btn,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.identifier == 'corsair_shortcuts_help',
          ),
        );
        expect(semFinder, findsOneWidget);
        expect(find.text('Keyboard shortcuts'), findsOneWidget);

        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(_key('corsair_shortcuts_dialog'), findsOneWidget);
        expect(find.text('Keyboard Shortcuts'), findsOneWidget);
        expect(find.text('Space'), findsOneWidget);

        await tester.tap(_key('corsair_shortcuts_close'));
        await tester.pumpAndSettle();
        expect(_key('corsair_shortcuts_dialog'), findsNothing);
      } finally {
        semantics.dispose();
      }
    });
  });

  testWidgets('a card says what it is where people tap it', (tester) async {
    final semantics = tester.ensureSemantics();
    final definition = CardDefinition(
      id: 'TEST-001',
      name: 'Example Defender',
      colors: const {.blue},
      type: .character,
      cost: 2,
      power: 3000,
      counter: 1000,
      keywords: const {.blocker},
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: Center(
          child: BoardCardTile(
            definition: definition,
            words: const GameWords(),
            onTap: () {},
            onInspect: () {},
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Example Defender'))),
      isSemantics(
        label:
            'Example Defender (TEST-001), character, cost 2, power 3000, '
            'counter 1000, Blocker',
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    semantics.dispose();
  });
}
