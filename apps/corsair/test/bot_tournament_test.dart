import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// Lets `p1` win each game between bots at once.
class _QuickPairPlayer implements PairPlayer {
  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) =>
      Stream.fromIterable([
        for (var i = 0; i < pairs.length; i++)
          (i, const MatchupRecord(winsGoingFirst: 1)),
      ]);

  @override
  void close() {}
}

void main() {
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  /// Opens the app as if the page was loaded, with what the device kept.
  Future<void> open(WidgetTester tester, {String? at}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(
          storage: storage,
          openPairs: (_) => _QuickPairPlayer(),
        ),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
  }

  BotTournament run() => BotTournamentStore(storage).load()!;

  TableCubit table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>();

  testWidgets('a whole tournament without an account', (tester) async {
    await open(tester);
    await tap(tester, 'corsair_mode_bot_tournament_button');
    await tap(tester, 'corsair_bot_tournament_new');
    await tap(tester, 'corsair_bot_tournament_players_4');
    await tap(tester, 'corsair_bot_tournament_difficulty_novice');
    await tap(tester, 'corsair_bot_tournament_confirm');
    await tap(tester, 'corsair_lobby_deck_starter-red');
    await tap(tester, 'corsair_bot_tournament_play');
    final game = BotTournamentRules.myGame(run())!;
    final active = table(tester).state as TableActive;
    expect(active.projectedState.matchId, game.id);
    expect(active.p2Handle, run().entrants[game.p2].name);
    expect(
      active.projectedState.p2.leader.cardId,
      run().entrants[game.p2].deck.leaderId,
    );

    // Leaving is not losing, and the same game goes on after a reload.
    await tap(tester, 'corsair_back');
    expect(find.text('Continue Game'), findsOneWidget);
    await open(tester, at: CorsairRoutes.botTournamentGame);
    expect(
      (table(tester).state as TableActive).projectedState.matchId,
      game.id,
    );
    await table(tester).concede();
    await tester.pumpAndSettle();
    expect(run().tournament.rounds, hasLength(2));
    // It is a normal result of the deck.
    expect(MatchLogStore(storage).results().single.won, isFalse);
    await tap(tester, 'corsair_back');
    expect(find.textContaining('Round 2: you play'), findsOneWidget);

    while (!run().tournament.isOver) {
      await tap(tester, 'corsair_bot_tournament_play');
      await table(tester).concede();
      await tester.pumpAndSettle();
      await tap(tester, 'corsair_back');
    }
    expect(find.text('You are number 4 of 4.'), findsOneWidget);
  });

  testWidgets('without a game, its address leads to the tournament', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.botTournamentGame);
    expect(byName('corsair_bot_tournament_new'), findsOneWidget);
  });

  testWidgets('signed out, the page with the tournaments leads there', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.tournaments);
    await tap(tester, 'corsair_tournaments_bots');
    expect(find.text('Tournament Against Bots'), findsOneWidget);
  });
}
