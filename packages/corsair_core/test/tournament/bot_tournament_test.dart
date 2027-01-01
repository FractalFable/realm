import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final deck = buildStarterDeck(.red);

  BotTournament start({
    int players = 8,
    int? bracketSize,
    int seed = 7,
    String name = 'Me',
  }) => BotTournamentRules.start(
    catalog,
    deck: deck,
    playerName: name,
    players: players,
    difficulty: .novice,
    seed: seed,
    bracketSize: bracketSize,
  );

  /// Lets the lower number win each game of the bots that can be played.
  BotTournament playBots(BotTournament run) {
    var next = run;
    for (
      var games = BotTournamentRules.botGames(next);
      games.isNotEmpty &&
          next.tournament.rounds.length == run.tournament.rounds.length;
      games = BotTournamentRules.botGames(next)
    ) {
      next = BotTournamentRules.finish(
        next,
        games.first.id,
        winner: games.first.p1,
      );
    }
    return next;
  }

  BotTournament win(BotTournament run) => BotTournamentRules.finish(
    run,
    BotTournamentRules.myGame(run)!.id,
    winner: BotTournament.me,
  );

  test('bots have names of their own and as many decks as there are', () {
    for (final players in BotTournamentRules.sizes) {
      final run = start(players: players);
      final bots = run.entrants.skip(1);
      expect(run.entrants, hasLength(players));
      expect({for (final bot in bots) bot.name}, hasLength(players - 1));
      final decks = BotTournamentRules.decksIn(catalog).length;
      expect({
        for (final bot in bots) bot.deck.name,
      }, hasLength(players - 1 < decks ? players - 1 : decks));
    }
  });

  test('no bot has the name of the person', () {
    final run = start(players: 32, name: ' leon ');
    final names = {
      for (final entrant in run.entrants) entrant.name.trim().toLowerCase(),
    };
    expect(names, hasLength(32));
  });

  test('a winner who is not in the game changes nothing', () {
    final run = start();
    final id = BotTournamentRules.myGame(run)!.id;
    expect(
      identical(BotTournamentRules.finish(run, id, winner: 99), run),
      isTrue,
    );
  });

  test('every seat has a game, and each result counts once', () {
    final run = start();
    final mine = BotTournamentRules.myGame(run)!;
    final bots = BotTournamentRules.botGames(run);
    expect(mine.p1, BotTournament.me);
    expect({
      for (final game in [mine, ...bots]) ...[game.p1, game.p2],
    }, hasLength(8));
    final once = win(run);
    expect(once.tournament.pairingOf(0)!.winner, 0);
    expect(BotTournamentRules.myGame(once), isNull);
    expect(
      identical(
        BotTournamentRules.finish(once, mine.id, winner: mine.p2),
        once,
      ),
      isTrue,
    );
    // The others can be done before the person has begun.
    final waiting = playBots(run);
    expect(BotTournamentRules.botGames(waiting), isEmpty);
    expect(BotTournamentRules.myGame(waiting)!.id, mine.id);
    expect(win(waiting).tournament.rounds, hasLength(2));
  });

  test('results can come in any order, and after it was kept', () {
    BotTournament kept(BotTournament run) => BotTournament.fromJson(
      (jsonDecode(jsonEncode(run.toJson())) as Map).cast(),
    );
    final one = kept(playBots(kept(win(start()))));
    final other = win(playBots(start()));
    expect(jsonEncode(one.toJson()), jsonEncode(other.toJson()));
  });

  test('who wins everything wins the bracket, in two games each', () {
    var run = start(bracketSize: 4);
    final chosen = <bool>[];
    while (!run.tournament.isOver) {
      if (BotTournamentRules.myGame(run) case final game?) {
        if (run.tournament.rounds.last.isBracket) {
          chosen.add(GameEngine.turnOrderChooser(game.seed) == .p1);
        }
        run = win(run);
      }
      run = playBots(run);
    }
    expect(TournamentRules.ranking(run.tournament).first, 0);
    expect(run.tournament.rounds, hasLength(5));
    // The first seed chooses, and then whoever has lost.
    expect(chosen, [true, false, true, false]);
  });

  test('after the person has left, the bots play to the end', () {
    var run = BotTournamentRules.leave(start());
    expect(run.isPlaying, isFalse);
    expect(BotTournamentRules.myGame(run), isNull);
    while (!run.tournament.isOver) {
      run = playBots(run);
    }
    expect(TournamentRules.ranking(run.tournament).last, 0);
  });

  test('a bot whose deck is not legal any more is out', () {
    final run = start();
    final game = BotTournamentRules.myGame(run)!;
    final broken = BotTournament(
      seed: run.seed,
      difficulty: run.difficulty,
      entrants: [
        for (final (number, entrant) in run.entrants.indexed)
          if (number == game.p2)
            TournamentEntrant(
              name: entrant.name,
              deck: DeckList(
                name: 'Old',
                leaderId: deck.leaderId,
                mainDeck: const [],
              ),
            )
          else
            entrant,
      ],
      tournament: run.tournament,
    );
    final checked = BotTournamentRules.checked(broken, catalog);
    expect(checked.tournament.player(game.p2).isOut, isTrue);
    expect(checked.tournament.pairingOf(0)!.winner, 0);
    expect(identical(BotTournamentRules.checked(run, catalog), run), isTrue);
  });

  test('a single match goes as the same one at the table', () {
    for (final seed in [1, 2, 3]) {
      final pair = MatchPair(
        deck: deck,
        opponent: buildStarterDeck(.blue),
        seed: seed,
        difficulty: .novice,
        isSingle: true,
      );
      final record = MatchPair.fromJson(
        (jsonDecode(jsonEncode(pair.toJson())) as Map).cast(),
      ).play(catalog);
      expect(record.games, 1);
      final engine = GameEngine(catalog);
      final bot = SoloBot(catalog, difficulty: .novice);
      var state = engine
          .createMatch(
            matchId: 'table',
            p1Deck: pair.deck,
            p2Deck: pair.opponent,
            seed: seed,
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        final seat =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        state = engine
            .applyAction(state, seat, bot.chooseAction(state, seat))
            .valueOrNull!;
      }
      expect(record.wins == 1, state.winner == PlayerSeat.p1);
    }
  });
}
