import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../held_pair_player.dart';

void main() {
  setUpAll(loadRealmFonts);

  final catalog = buildDefaultCorsairCatalog();
  late BotTournamentCubit cubit;
  late List<HeldPairPlayer> players;
  late List<BotTournamentGame> played;
  String? unfinished;

  setUp(() {
    players = [];
    played = [];
    unfinished = null;
    cubit = BotTournamentCubit(
      catalog: catalog,
      store: BotTournamentStore(MemoryAppStorage()),
      openPlayer: (_) {
        players.add(HeldPairPlayer());
        return players.last;
      },
      newSeed: () => 4,
    );
    addTearDown(cubit.close);
  });

  void start({int count = 8, int? bracketSize}) => cubit.start(
    deck: buildStarterDeck(.red),
    playerName: 'You',
    players: count,
    difficulty: .planning,
    bracketSize: bracketSize,
  );

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 900),
    double textScale = 1,
    ui.Brightness brightness = .light,
    int seed = 0xFF1D4ED8,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          key: UniqueKey(),
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: seed),
          brightness: brightness,
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: RealmPage(
              child: BotTournamentScreen(
                playerName: 'You',
                pickDeck: (_) async => buildStarterDeck(.green),
                onPlay: played.add,
                onBack: () {},
                unfinishedGame: unfinished,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  /// Plays to the end. The person wins while [wins], and then no more.
  Future<void> playOn(WidgetTester tester, {int wins = 99, int? rounds}) async {
    var left = wins;
    while (!cubit.state.run!.tournament.isOver &&
        cubit.state.run!.tournament.rounds.length != rounds) {
      if (cubit.myGame case final game?) {
        cubit.gameEnded(game.id, hasWon: left-- > 0);
      }
      await tester.pump();
      players.last.answerAll();
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('from nothing to the first game', (tester) async {
    await pump(tester);
    await tap(tester, 'corsair_bot_tournament_new');
    await tap(tester, 'corsair_bot_tournament_players_16');
    await tap(tester, 'corsair_bot_tournament_bracket_16');
    // No bracket is larger than the tournament.
    await tap(tester, 'corsair_bot_tournament_players_4');
    expect(byName('corsair_bot_tournament_bracket_8'), findsNothing);
    await tap(tester, 'corsair_bot_tournament_difficulty_novice');
    await tap(tester, 'corsair_bot_tournament_confirm');
    final run = cubit.state.run!;
    expect(run.entrants, hasLength(4));
    expect(run.entrants.first.deck.name, buildStarterDeck(.green).name);
    expect(run.difficulty, BotDifficulty.novice);
    expect(run.tournament.bracketSize, 0);
    expect(find.textContaining('Round 1: you play'), findsOneWidget);
    // Bots play at once, and names are not followed by "you" twice.
    expect(find.text('Playing'), findsOneWidget);
    expect(find.textContaining('You (you)'), findsNothing);
    await tap(tester, 'corsair_bot_tournament_play');
    expect(played.single.id, cubit.myGame!.id);
  });

  testWidgets('a game that was left goes on', (tester) async {
    start();
    unfinished = cubit.myGame!.id;
    await pump(tester);
    expect(find.text('Continue Game'), findsOneWidget);
  });

  testWidgets('it says for whom the player waits', (tester) async {
    start();
    await pump(tester);
    cubit.gameEnded(cubit.myGame!.id, hasWon: true);
    await tester.pumpAndSettle();
    expect(find.textContaining('Round 1: you beat'), findsOneWidget);
    expect(find.textContaining('3 games of this round'), findsOneWidget);
    expect(byName('corsair_bot_tournament_play'), findsNothing);
  });

  testWidgets('the winner, and a new tournament', (tester) async {
    start();
    await pump(tester);
    await playOn(tester);
    expect(find.text('You won the tournament!'), findsOneWidget);
    expect(byName('corsair_bot_tournament_leave'), findsNothing);
    // It is over, so nobody asks whether it may go.
    await tap(tester, 'corsair_bot_tournament_new');
    expect(byName('corsair_bot_tournament_dialog'), findsOneWidget);
  });

  testWidgets('leaving asks first', (tester) async {
    start();
    await pump(tester);
    await tap(tester, 'corsair_bot_tournament_leave');
    await tap(tester, 'corsair_tournament_confirm_no');
    expect(cubit.state.run!.isPlaying, isTrue);
    await tap(tester, 'corsair_bot_tournament_leave');
    await tap(tester, 'corsair_tournament_confirm_yes');
    expect(find.text('You have left the tournament'), findsOneWidget);
  });

  testWidgets('who is not in the bracket is told so', (tester) async {
    start(bracketSize: 4);
    await pump(tester);
    await playOn(tester, wins: 0, rounds: 4);
    expect(find.text('You are done'), findsOneWidget);
  });

  for (final (size, scale, brightness, seed) in [
    (const Size(1920, 1080), 1.0, ui.Brightness.light, 0xFF1D4ED8),
    (const Size(390, 844), 1.0, ui.Brightness.dark, 0xFFB91C1C),
    (const Size(320, 568), 1.0, ui.Brightness.light, 0xFFB91C1C),
    (const Size(844, 390), 2.0, ui.Brightness.dark, 0xFF1D4ED8),
  ]) {
    testWidgets('fits at $size with text at $scale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await pump(
          tester,
          size: size,
          textScale: scale,
          brightness: brightness,
          seed: seed,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }

      await check();
      await tap(tester, 'corsair_bot_tournament_new');
      expect(tester.takeException(), isNull);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await tap(tester, 'corsair_bot_tournament_cancel');
      start(bracketSize: 4);
      await check();
      await playOn(tester, rounds: 4);
      await check();
      await playOn(tester);
      await check();
      semantics.dispose();
    });
  }
}
