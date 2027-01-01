import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final match = GameEngine(catalog)
      .createMatch(
        matchId: 'clock',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!
      .copyWith(pendingPrompt: const MulliganPrompt(player: .p1));
  final clock = find.byKey(const ValueKey('corsair_turn_clock'));

  for (final (size, brightness, color) in const [
    (Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF0B6E4F),
    (Size(320, 568), Brightness.light, 0xFF0B6E4F),
    (Size(568, 320), Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('the time that is left counts down at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      var now = 5000000;
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        nowMs: () => now,
      );
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'clock');
      // A phone has it below the name of the opponent.
      final you = size.width < 640 ? 'You: ' : '';
      Future<void> show(
        TurnClockDto? turnClock, {
        GameState? state,
        ViewerRole viewer = .p1,
        GameClockDto? gameClock,
      }) async {
        repo.emit(
          MatchSnapshotMessage(
            state: projectGameState(state ?? match, viewer),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
            turnClock: turnClock,
            gameClock: gameClock,
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(nowMs: () => now),
          ),
        ),
      );
      await show(null);
      expect(clock, findsNothing);

      await show(const TurnClockDto(seat: .p1, remainingMs: 125000));
      expect(clock.hitTestable(), findsOneWidget);
      expect(find.text('${you}2:05'), findsOneWidget);
      now += 3000;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('${you}2:02'), findsOneWidget);
      expect(find.bySemanticsLabel('Time left for you: 2:02'), findsOneWidget);

      now += 62000;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1:00 or you lose'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      // Nobody else gets the warning that is for the player.
      await show(const TurnClockDto(seat: .p1, remainingMs: 9000), viewer: .p2);
      expect(find.text('0:09'), findsOneWidget);
      now += 20000;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('0:00'), findsOneWidget);

      // A game of a tournament has a time of its own, also without the other.
      for (final turn in [
        const TurnClockDto(seat: .p1, remainingMs: 125000),
        null,
      ]) {
        await show(turn, gameClock: const GameClockDto(remainingMs: 1864000));
        expect(find.text('31:04').hitTestable(), findsOneWidget);
        expect(clock, turn == null ? findsNothing : findsOneWidget);
        await show(
          turn,
          gameClock: GameClockDto(
            remainingMs: 300000,
            lastTurn: match.turnNumber + 2,
          ),
        );
        expect(find.text('3 turns left · 5:00').hitTestable(), findsOneWidget);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(tester.takeException(), isNull);
      }

      await show(
        null,
        gameClock: GameClockDto(remainingMs: 0, lastTurn: match.turnNumber),
      );
      expect(find.text('Last turn · 0:00'), findsOneWidget);

      await show(
        null,
        state: match.copyWith(
          phase: .gameOver,
          clearPrompt: true,
          winner: .p2,
          endReason: .timeLimit,
        ),
      );
      expect(clock, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('corsair_match_end_close')));
      await tester.pumpAndSettle();
      expect(clock, findsNothing);
      expect(find.textContaining('Out of Time'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
