import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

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
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finishSetupToMain(TableCubit cubit) async {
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

  group('local replay recording', () {
    testWidgets('a replay dims no card of the hand', (tester) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startSoloBot(
        playerDeck: redDeck,
        botDeck: blueDeck,
        seed: 77,
      );
      await finishSetupToMain(cubit);
      final step = cubit.buildLocalReplay()!.actions.length;
      await cubit.concede();
      await cubit.openLocalReplay();
      cubit.seekReplay(step);
      await pumpTable(tester, cubit);
      final active = cubit.state as TableActive;
      expect(active.projectedState.activePlayer, active.bottomSeat);
      expect(active.projectedState.phase, TurnPhase.main);
      final hand = tester.widgetList<BoardCardTile>(
        find.descendant(
          of: _key('corsair_open_hand_${active.bottomSeat.name}'),
          matching: find.byType(BoardCardTile),
        ),
      );
      expect(hand, isNotEmpty);
      expect(hand.where((tile) => tile.dimmed || tile.lacksEnergy), isEmpty);
    });

    test('records solo bot match and opens deterministic replay', () async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);

      await cubit.startSoloBot(
        playerDeck: redDeck,
        botDeck: blueDeck,
        seed: 77,
        playerHandle: 'Captain',
        botHandle: 'AI Opponent',
      );
      await cubit.concede();

      final record = cubit.buildLocalReplay();
      expect(record, isNotNull);
      expect(record!.seed, 77);
      expect(record.p1Deck, redDeck);
      expect(record.p2Deck, blueDeck);
      expect(record.actions, isNotEmpty);

      final replayedEnd = replayToStep(catalog, record, record.actions.length);
      expect(replayedEnd.valueOrNull?.isGameOver, isTrue);

      await cubit.openLocalReplay();
      final active = cubit.state as TableActive;
      expect(active.mode, TableMode.replay);
      expect(active.p1Handle, 'Captain');
      expect(active.p2Handle, 'AI Opponent');
      expect(active.replayStep, 0);
      expect(active.replayTotalSteps, record.actions.length);
    });

    test(
      'records goldfish match actions and returns null after reset',
      () async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);

        await cubit.startGoldfish(playerDeck: redDeck, seed: 23);
        await finishSetupToMain(cubit);
        await cubit.endTurn();
        await cubit.concede();

        final record = cubit.buildLocalReplay();
        expect(record, isNotNull);
        expect(record!.seed, 23);
        expect(record.actions.length, greaterThanOrEqualTo(3));

        await cubit.reset();
        expect(cubit.buildLocalReplay(), isNull);
      },
    );
  });

  for (final (size, brightness, seed) in const [
    (Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF0B6E4F),
  ]) {
    testWidgets('a try leads back to its replay ($size)', (tester) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startSoloBot(playerDeck: redDeck, botDeck: blueDeck);
      await finishSetupToMain(cubit);
      final step = cubit.localReplayRecord!.actions.length;
      await cubit.concede();
      await cubit.openLocalReplay(initialStep: step);
      cubit.playFromHere();
      await pumpTable(
        tester,
        cubit,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      TableActive table() => cubit.state as TableActive;

      await tester.tap(find.byTooltip('Back to Review'));
      await tester.pumpAndSettle();
      expect(table().replayStep, step);
      expect(find.byTooltip('Back to Review'), findsNothing);

      cubit.playFromHere();
      await cubit.concede();
      await tester.pumpAndSettle();
      expect(find.textContaining('Try over'), findsOneWidget);
      expect(_key('corsair_watch_local_replay'), findsNothing);
      await tester.tap(_key('corsair_try_again'));
      await tester.pumpAndSettle();
      expect(table().isPlaying, isTrue);
      expect(table().triedFrom, step);

      await cubit.concede();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_match_end_close'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_back_to_review'));
      await tester.pumpAndSettle();
      expect(table().mode, TableMode.replay);
      expect(table().replayStep, step);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, brightness, seed) in const [
    (Size(1920, 1080), Brightness.light, 0xFF6B2D5C),
    (Size(1280, 800), Brightness.dark, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF0B6E4F),
    (Size(320, 568), Brightness.light, 0xFF0B6E4F),
  ]) {
    testWidgets('goes back to a checkpoint ($size)', (tester) async {
      final isPhone = size.width < 640;
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startSoloBot(playerDeck: redDeck, botDeck: blueDeck);
      await pumpTable(
        tester,
        cubit,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      TableActive table() => cubit.state as TableActive;
      Future<void> tap(String name) async {
        await tester.tap(_key(name));
        await tester.pumpAndSettle();
      }

      Future<void> concede() async {
        await cubit.concede();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        await tap('corsair_match_end_close');
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pumpAndSettle();
      expect(find.textContaining('when the match is over'), findsOneWidget);
      expect(_key('corsair_back_to_checkpoint'), findsNothing);
      await finishSetupToMain(cubit);
      await concede();
      expect(_key('corsair_play_again'), findsOneWidget);
      // On a phone, it is in the menu.
      expect(
        _key('corsair_watch_local_replay'),
        isPhone ? findsNothing : findsOneWidget,
      );
      await tap('corsair_table_menu');
      expect(_key('corsair_watch_local_replay'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tap('corsair_back_to_checkpoint');
      expect(table().isTry, isTrue);
      expect(find.textContaining('keeps its result'), findsOneWidget);
      await finishSetupToMain(cubit);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pumpAndSettle();
      expect(cubit.checkpoints, hasLength(2));

      // A try can be left before it is over. The newest is the first.
      await tap('corsair_table_menu');
      await tap('corsair_menu_checkpoint');
      expect(find.text('Checkpoint 1 · before the first turn'), findsOneWidget);
      await tap('corsair_checkpoint_0');
      expect(table().isViewerMainPhase, isTrue);

      await concede();
      expect(_key('corsair_try_again'), findsNothing);
      await tap('corsair_table_menu');
      await tap('corsair_try_again');
      expect(table().isViewerMainPhase, isTrue);
      await concede();
      await tap('corsair_back_to_checkpoint');
      await tap('corsair_checkpoint_cancel');
      expect(table().projectedState.isGameOver, isTrue);
      await tap('corsair_back_to_review');
      expect(table().mode, TableMode.replay);
      expect(tester.takeException(), isNull);
    });
  }

  group('replay auto-play timer', () {
    test('advances at 1x and 2x and stops at end of replay', () async {
      final recorder = TableCubit(catalog: catalog);
      addTearDown(recorder.close);
      await recorder.startGoldfish(playerDeck: redDeck, seed: 11);
      await finishSetupToMain(recorder);
      await recorder.endTurn();
      final record = recorder.localReplayRecord!;
      expect(record.actions.length, greaterThanOrEqualTo(3));

      final cubit = TableCubit(
        catalog: catalog,
        replayStepInterval: const Duration(milliseconds: 60),
      );
      addTearDown(cubit.close);
      await cubit.loadReplay(record: record);

      cubit.toggleReplayAutoPlay();
      expect((cubit.state as TableActive).replayPlaying, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect((cubit.state as TableActive).replayStep, greaterThanOrEqualTo(1));

      cubit.toggleReplaySpeed();
      expect((cubit.state as TableActive).replaySpeed, 2);

      // Wait until auto-play completes and pauses cleanly at the final step.
      await Future<void>.delayed(
        Duration(milliseconds: record.actions.length * 45 + 120),
      );
      final ended = cubit.state as TableActive;
      expect(ended.replayStep, record.actions.length);
      expect(ended.replayPlaying, isFalse);

      // Toggling play at the end restarts from step 0.
      cubit.toggleReplayAutoPlay();
      expect((cubit.state as TableActive).replayStep, 0);
      expect((cubit.state as TableActive).replayPlaying, isTrue);
      cubit.pauseReplay();
      expect((cubit.state as TableActive).replayPlaying, isFalse);
    });

    test(
      'seekReplay, reset, and close cancel active auto-play timer',
      () async {
        final recorder = TableCubit(catalog: catalog);
        addTearDown(recorder.close);
        await recorder.startGoldfish(playerDeck: redDeck, seed: 19);
        await finishSetupToMain(recorder);
        await recorder.endTurn();
        final record = recorder.localReplayRecord!;

        final cubit = TableCubit(
          catalog: catalog,
          replayStepInterval: const Duration(milliseconds: 40),
        );
        await cubit.loadReplay(record: record);

        // seekReplay cancels auto-play.
        cubit
          ..toggleReplayAutoPlay()
          ..seekReplay(1);
        final afterSeek = cubit.state as TableActive;
        expect(afterSeek.replayPlaying, isFalse);
        expect(afterSeek.replayStep, 1);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect((cubit.state as TableActive).replayStep, 1);

        // reset cancels auto-play.
        cubit.toggleReplayAutoPlay();
        await cubit.reset();
        expect(cubit.state, const TableIdle());
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(cubit.state, const TableIdle());

        // close cancels auto-play without throwing.
        await cubit.loadReplay(record: record);
        cubit.toggleReplayAutoPlay();
        await cubit.close();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(cubit.isClosed, isTrue);
      },
    );
  });

  group('local replay & auto-play UI', () {
    for (final (size, isCompact) in const [
      (Size(1920, 1080), false),
      (Size(390, 844), true),
      (Size(844, 390), true),
    ]) {
      testWidgets('has room for a review at $size', (tester) async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await cubit.startGoldfish(playerDeck: redDeck, seed: 31);
        await finishSetupToMain(cubit);
        await cubit.concede();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF6B2D5C,
            ),
            home: BlocProvider.value(
              value: cubit,
              child: GameTableScreen(
                reviewBuilder: (_, replay, {required isCompact}) =>
                    Text('Review $isCompact ${replay.replayStep}'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Review '), findsOneWidget); // The button.
        if (!isCompact) {
          // Whoever read the log of the match still finds the review.
          await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('corsair_action_log_close')),
            findsOneWidget,
          );
        }

        await cubit.openLocalReplay();
        await tester.pumpAndSettle();
        expect(find.text('Review $isCompact 0'), findsOneWidget);
        // On a phone on its side too, the buttons are in view.
        final next = find.byKey(const ValueKey('corsair_replay_next'));
        expect(next.hitTestable(), findsOneWidget);
        cubit.stepReplay(1);
        await tester.pumpAndSettle();
        expect(find.text('Review $isCompact 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (!isCompact) {
          // The log is on top of the table, and not of the review.
          final review = tester.getRect(find.text('Review false 1'));
          await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
          await tester.pumpAndSettle();
          expect(tester.getRect(find.text('Review false 1')), review);
          expect(
            tester
                .getRect(find.byKey(const ValueKey('corsair_window_log')))
                .overlaps(review),
            isFalse,
          );
        }
      });
    }

    for (final (brightness, seed, size, label) in const [
      (Brightness.light, 0xFF6B2D5C, Size(1280, 800), 'desktop light plum'),
      (Brightness.dark, 0xFF0B6E4F, Size(360, 800), 'mobile dark teal'),
    ]) {
      testWidgets(
        'game-over shows Review Match & Copy Replay JSON and opens replay '
        'controls ($label)',
        (tester) async {
          String? copiedText;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method == 'Clipboard.setData') {
                  final args = call.arguments as Map<Object?, Object?>;
                  copiedText = args['text'] as String?;
                }
                return null;
              });
          addTearDown(
            () => TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null),
          );

          final cubit = TableCubit(
            catalog: catalog,
            replayStepInterval: const Duration(seconds: 5),
          );
          addTearDown(cubit.close);
          await cubit.startGoldfish(playerDeck: redDeck, seed: 31);
          await finishSetupToMain(cubit);
          await cubit.concede();

          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
          );

          expect(tester.takeException(), isNull);
          expect(_key('corsair_watch_local_replay'), findsOneWidget);
          expect(_key('corsair_play_again'), findsOneWidget);

          await tester.tap(_key('corsair_table_menu'));
          await tester.pumpAndSettle();
          await tester.tap(_key('corsair_copy_local_replay'));
          await tester.pumpAndSettle();
          expect(copiedText, isNotNull);
          final decoded = ReplayRecord.fromJson(
            jsonDecode(copiedText!) as Map<String, Object?>,
          );
          expect(decoded.seed, 31);
          expect(find.text('Replay JSON copied'), findsOneWidget);

          await tester.tap(_key('corsair_watch_local_replay'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Replay JSON copied'), findsNothing);
          expect(_key('corsair_replay_bar'), findsOneWidget);
          expect(_key('corsair_replay_play_pause'), findsOneWidget);
          expect(_key('corsair_replay_speed'), findsOneWidget);
          expect(find.text('1x'), findsOneWidget);

          // Speed toggle switches between 1x and 2x.
          await tester.tap(_key('corsair_replay_speed'));
          await tester.pumpAndSettle();
          expect(find.text('2x'), findsOneWidget);

          // P keyboard shortcut toggles auto-play on and off.
          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await tester.pump();
          expect((cubit.state as TableActive).replayPlaying, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await tester.pump();
          expect((cubit.state as TableActive).replayPlaying, isFalse);
        },
      );
    }

    testWidgets('hides local replay actions on online game-over banner', (
      tester,
    ) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'online-end');

      final initial = GameEngine(catalog)
          .createMatch(
            matchId: 'online-end',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 5,
          )
          .valueOrNull!;
      final ended = initial.copyWith(
        phase: .gameOver,
        clearPrompt: true,
        winner: .p1,
        endReason: .concede,
      );
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(ended, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Bravo',
        ),
      );
      await pumpTable(tester, cubit);

      expect(_key('corsair_game_over_banner'), findsOneWidget);
      expect(_key('corsair_watch_local_replay'), findsNothing);
      expect(_key('corsair_play_again'), findsNothing);
      await tester.tap(_key('corsair_table_menu'));
      await tester.pumpAndSettle();
      expect(_key('corsair_copy_local_replay'), findsNothing);
    });

    for (final (size, textScale) in const [
      (Size(320, 568), 1.0),
      (Size(390, 844), 1.0),
      (Size(390, 844), 2.0),
      (Size(844, 390), 2.0),
      (Size(1920, 1080), 1.0),
    ]) {
      testWidgets('plays again from the end of a match at $size, text '
          'x$textScale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await cubit.startSoloBot(playerDeck: redDeck, seed: 31);
        await finishSetupToMain(cubit);
        await cubit.concede();
        await pumpTable(tester, cubit, size: size);

        expect(tester.takeException(), isNull);
        // The cards of a hand cover each other, the buttons must not.
        final hidden = await controlsOutOfReach(tester.pumpAndSettle);
        expect(hidden.join(), isNot(matches('Play|Review')));
        // The check has scrolled to other controls. The wide letters of the test
        // make the button higher than its place, so tap the part in sight.
        await tester.ensureVisible(_key('corsair_play_again'));
        await tester.pumpAndSettle();
        final button = tester.getRect(_key('corsair_play_again'));
        await tester.tapAt(button.bottomCenter - const Offset(0, 16));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(_key('corsair_game_over_banner'), findsNothing);
        expect((cubit.state as TableActive).isPlaying, isTrue);
        expect(cubit.localReplayRecord!.seed, isNot(31));
      });
    }

    for (final (brightness, seed, size, label) in const [
      (Brightness.light, 0xFF6B2D5C, Size(1280, 800), 'desktop light plum'),
      (Brightness.dark, 0xFF0B6E4F, Size(360, 800), 'mobile dark teal'),
    ]) {
      testWidgets(
        'replay dock slider scrubs steps, stops auto-play, and copies JSON '
        '($label)',
        (tester) async {
          String? copiedText;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method == 'Clipboard.setData') {
                  final args = call.arguments as Map<Object?, Object?>;
                  copiedText = args['text'] as String?;
                }
                return null;
              });
          addTearDown(
            () => TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null),
          );

          final recorder = TableCubit(catalog: catalog);
          addTearDown(recorder.close);
          await recorder.startGoldfish(playerDeck: redDeck, seed: 37);
          await finishSetupToMain(recorder);
          await recorder.endTurn();
          await recorder.concede();
          final record = recorder.localReplayRecord!;
          final total = record.actions.length;
          expect(total, greaterThanOrEqualTo(3));

          final cubit = TableCubit(
            catalog: catalog,
            replayStepInterval: const Duration(seconds: 5),
          );
          addTearDown(cubit.close);
          await cubit.loadReplay(record: record);
          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
          );

          expect(tester.takeException(), isNull);
          final initialSlider = tester.widget<RealmSlider>(
            _key('corsair_replay_slider'),
          );
          expect(initialSlider.max, total);
          expect(initialSlider.value, 0);

          // Start auto-play, then scrub to the final step via the slider.
          cubit.toggleReplayAutoPlay();
          await tester.pump();
          expect((cubit.state as TableActive).replayPlaying, isTrue);

          initialSlider.onChanged!(total);
          await tester.pumpAndSettle();

          final afterScrub = cubit.state as TableActive;
          expect(afterScrub.replayStep, total);
          expect(afterScrub.replayPlaying, isFalse);
          expect(find.text('Step $total / $total'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Copy Replay JSON directly from the replay dock.
          await tester.ensureVisible(_key('corsair_replay_copy_json'));
          await tester.tap(_key('corsair_replay_copy_json'));
          await tester.pumpAndSettle();
          expect(copiedText, isNotNull);
          final decoded = ReplayRecord.fromJson(
            jsonDecode(copiedText!) as Map<String, Object?>,
          );
          expect(decoded.seed, 37);
          expect(find.text('Replay JSON copied'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'imports validated Replay JSON from idle and replay dock ($label)',
        (tester) async {
          Future<ReplayRecord> recordGoldfish(int matchSeed) async {
            final recorder = TableCubit(catalog: catalog);
            addTearDown(recorder.close);
            await recorder.startGoldfish(playerDeck: redDeck, seed: matchSeed);
            await finishSetupToMain(recorder);
            await recorder.endTurn();
            await recorder.concede();
            return recorder.localReplayRecord!;
          }

          final record1 = await recordGoldfish(41);
          final record2 = await recordGoldfish(42);
          final incompatibleMap = record1.toJson();
          final p1DeckMap = Map<String, Object?>.from(
            incompatibleMap['p1Deck']! as Map<Object?, Object?>,
          )..['leaderId'] = 'UNKNOWN-999';
          incompatibleMap['p1Deck'] = p1DeckMap;

          final cubit = TableCubit(
            catalog: catalog,
            replayStepInterval: const Duration(seconds: 5),
          );
          addTearDown(cubit.close);
          await pumpTable(
            tester,
            cubit,
            brightness: brightness,
            seed: seed,
            size: size,
          );

          expect(tester.takeException(), isNull);
          expect(_key('corsair_import_replay_button'), findsOneWidget);

          await tester.tap(_key('corsair_import_replay_button'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_dialog'), findsOneWidget);

          // Empty payload.
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_error'), findsOneWidget);

          // Malformed JSON syntax.
          await tester.enterText(
            _key('corsair_import_replay_field'),
            '{bad json',
          );
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_error'), findsOneWidget);

          // Missing required replay fields.
          await tester.enterText(
            _key('corsair_import_replay_field'),
            '{"matchId": "x"}',
          );
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_error'), findsOneWidget);

          // Incompatible with active card catalog.
          await tester.enterText(
            _key('corsair_import_replay_field'),
            jsonEncode(incompatibleMap),
          );
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_error'), findsOneWidget);
          expect(cubit.state, const TableIdle());

          // Valid replay loads from TableIdle.
          await tester.enterText(
            _key('corsair_import_replay_field'),
            jsonEncode(record1.toJson()),
          );
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          expect(_key('corsair_import_replay_dialog'), findsNothing);
          final loaded1 = cubit.state as TableActive;
          expect(loaded1.mode, TableMode.replay);
          expect(loaded1.replayRecord?.seed, 41);
          expect(_key('corsair_replay_bar'), findsOneWidget);
          expect(_key('corsair_replay_slider'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Import another replay from the replay dock.
          await tester.ensureVisible(_key('corsair_replay_import_json'));
          await tester.tap(_key('corsair_replay_import_json'));
          await tester.pumpAndSettle();
          await tester.enterText(
            _key('corsair_import_replay_field'),
            jsonEncode(record2.toJson()),
          );
          await tester.tap(_key('corsair_import_replay_submit'));
          await tester.pumpAndSettle();
          final loaded2 = cubit.state as TableActive;
          expect(loaded2.mode, TableMode.replay);
          expect(loaded2.replayRecord?.seed, 42);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
