import 'dart:math';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../game_engine.dart';
import '../game_state.dart';
import '../simulation/match_simulation.dart';
import '../solo_bot.dart';
import 'tournament.dart';
import 'tournament_rules.dart';

/// Somebody in a [BotTournament], and the deck that they play to the end.
@immutable
class const TournamentEntrant({
  required final String name,
  required final DeckList deck,
}) {
  /// Decodes what [toJson] wrote.
  factory TournamentEntrant.fromJson(Map<String, Object?> json) =>
      TournamentEntrant(
        name: json['name']! as String,
        deck: DeckList.fromJson((json['deck']! as Map).cast()),
      );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {'name': name, 'deck': deck.toJson()};
}

/// A tournament on one device, in which one person plays against bots.
/// [BotTournamentRules] says how it goes on.
@immutable
class BotTournament {
  /// Creates a [BotTournament].
  BotTournament({
    required this.seed,
    required this.difficulty,
    required List<TournamentEntrant> entrants,
    required this.tournament,
  }) : entrants = List.unmodifiable(entrants);

  /// Decodes what [toJson] wrote.
  factory BotTournament.fromJson(Map<String, Object?> json) => BotTournament(
    seed: json['seed']! as int,
    difficulty: BotDifficulty.fromName(json['difficulty']! as String),
    entrants: [
      for (final raw in json['entrants']! as List<Object?>)
        TournamentEntrant.fromJson((raw! as Map).cast()),
    ],
    tournament: Tournament.fromJson((json['tournament']! as Map).cast()),
  );

  /// The number of the person in [entrants]. All others are bots.
  static const me = 0;

  /// Decides everything that is left to chance, and tells tournaments apart.
  final int seed;

  /// How well the bots play.
  final BotDifficulty difficulty;

  /// Everybody by their number in [tournament].
  final List<TournamentEntrant> entrants;

  /// The rounds.
  final Tournament tournament;

  /// Whether the person has not left.
  bool get isPlaying =>
      !tournament.isOver && !tournament.player(BotTournament.me).isOut;

  /// This one with its next [tournament].
  BotTournament withTournament(Tournament tournament) => BotTournament(
    seed: seed,
    difficulty: difficulty,
    entrants: entrants,
    tournament: tournament,
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'seed': seed,
    'difficulty': difficulty.name,
    'entrants': [for (final entrant in entrants) entrant.toJson()],
    'tournament': tournament.toJson(),
  };
}

/// A game of a [BotTournament] that has no result yet.
@immutable
class const BotTournamentGame({
  /// Names this game and no other, in any tournament.
  required final String id,

  /// The number of who sits at [PlayerSeat.p1], which is where the person sits.
  required final int p1,
  required final int p2,

  /// Decides the deal, and who says whether they go first.
  required final int seed,
});

/// How a [BotTournament] goes on: by [TournamentRules], but nobody is ever late.
///
/// Each step returns the next tournament. One that is not possible returns the
/// same, so the same result can come twice.
abstract final class BotTournamentRules {
  /// How many can play, the person among them.
  static const sizes = [4, 8, 16, 32];

  /// Bots are always ready, and a person may take a week, so time stands still.
  static final _now = DateTime.utc(2000);

  static const _names = [
    'Ada', 'Bruno', 'Cleo', 'Dario', 'Edith', 'Felix', 'Greta', 'Hugo', //
    'Ines', 'Jonas', 'Kira', 'Leon', 'Mila', 'Nils', 'Olga', 'Pablo',
    'Quinn', 'Rosa', 'Sven', 'Tilda', 'Uma', 'Viktor', 'Wanda', 'Xaver',
    'Yara', 'Zeno', 'Alma', 'Boris', 'Carla', 'Denis', 'Elsa', 'Fabio',
  ];

  /// The decks of [catalog] that bots can play in [format].
  static List<DeckList> decksIn(CardCatalog catalog, {GameFormat? format}) => [
    for (final starter in catalog.starterDecks)
      if (validateDeck(starter.deck, catalog, format: format).isEmpty)
        starter.deck,
  ];

  /// Begins a tournament of [players], in which the person plays [deck]. No deck
  /// comes twice among the bots before each of [decksIn] is there, of which
  /// there has to be one in [format]. Who began in a format plays on when it
  /// changes.
  static BotTournament start(
    CardCatalog catalog, {
    required DeckList deck,
    required String playerName,
    required int players,
    required BotDifficulty difficulty,
    required int seed,
    int? bracketSize,
    GameFormat? format,
  }) {
    final random = Random(seed);
    final decks = decksIn(catalog, format: format)..shuffle(random);
    final mine = playerName.trim().toLowerCase();
    final names = [
      for (final name in _names)
        if (name.toLowerCase() != mine) name,
    ]..shuffle(random);
    return _goOn(
      BotTournament(
        seed: seed,
        difficulty: difficulty,
        entrants: [
          TournamentEntrant(name: playerName, deck: deck),
          for (var i = 0; i < players - 1; i++)
            TournamentEntrant(
              name: names[i % names.length],
              deck: decks[i % decks.length],
            ),
        ],
        tournament: TournamentRules.start(
          [for (var i = 0; i < players; i++) i],
          random: random,
          now: _now,
          bracketSize: bracketSize,
        ),
      ),
    );
  }

  /// The next game of the person, or `null` if they have to wait or are done.
  static BotTournamentGame? myGame(BotTournament run) =>
      _open(run).where((game) => game.p1 == BotTournament.me).firstOrNull;

  /// The games between bots that can be played now, in any order.
  static List<BotTournamentGame> botGames(BotTournament run) => [
    for (final game in _open(run))
      if (game.p1 != BotTournament.me) game,
  ];

  static Iterable<BotTournamentGame> _open(BotTournament run) => [
    if (!run.tournament.isOver)
      for (final pairing in run.tournament.rounds.last.pairings)
        if (!pairing.isOver) _gameOf(run, pairing),
  ];

  static BotTournamentGame _gameOf(
    BotTournament run,
    TournamentPairing pairing,
  ) {
    final TournamentPairing(:first, :game) = pairing;
    final second = pairing.second!;
    final (p1, p2) = second == BotTournament.me
        ? (second, first)
        : (first, second);
    final round = run.tournament.rounds.length;
    final chooser = TournamentRules.turnOrderChooser(run.tournament, pairing);
    final base = [round, first, game].fold(run.seed, simulationSeed);
    var seed = base;
    for (
      var i = 0;
      chooser != null &&
          GameEngine.turnOrderChooser(seed) !=
              (chooser == p1 ? PlayerSeat.p1 : PlayerSeat.p2);
      i++
    ) {
      seed = simulationSeed(base, i);
    }
    return BotTournamentGame(
      id: 'tournament-${run.seed}-$round-$first-$game',
      p1: p1,
      p2: p2,
      seed: seed,
    );
  }

  /// Counts the game [id], which [winner] won. Without one it did not end, and
  /// chance decides.
  static BotTournament finish(
    BotTournament run,
    String id, {
    required int? winner,
  }) {
    final game = _open(run).where((game) => game.id == id).firstOrNull;
    if (game == null ||
        winner != null && winner != game.p1 && winner != game.p2) {
      return run;
    }
    var tournament = run.tournament;
    for (final player in [game.p1, game.p2]) {
      tournament = _setReady(tournament, player);
    }
    tournament = TournamentRules.startGame(
      tournament,
      tournament.pairingOf(game.p1)!,
      id,
    );
    tournament = TournamentRules.finishGame(
      tournament,
      id,
      winner: winner ?? (game.seed.isEven ? game.p1 : game.p2),
      now: _now,
    );
    return _goOn(run.withTournament(tournament));
  }

  /// Takes the person out. The bots play on.
  static BotTournament leave(BotTournament run) =>
      _drop(run, const [BotTournament.me]);

  /// [run] without the bots whose decks are not legal in [catalog] any more.
  static BotTournament checked(BotTournament run, CardCatalog catalog) =>
      _drop(run, [
        for (final (number, entrant) in run.entrants.indexed)
          if (number != BotTournament.me &&
              !run.tournament.player(number).isOut &&
              validateDeck(entrant.deck, catalog).isNotEmpty)
            number,
      ]);

  static BotTournament _drop(BotTournament run, List<int> players) {
    final next = players.fold(run.tournament, TournamentRules.drop);
    return identical(next, run.tournament)
        ? run
        : _goOn(run.withTournament(next));
  }

  /// Begins the next round if this one is over, and the games between bots. In a
  /// game of the person, the bot is ready at once.
  static BotTournament _goOn(BotTournament run) {
    var next = run.withTournament(
      TournamentRules.advance(
        run.tournament,
        random: Random(simulationSeed(run.seed, run.tournament.rounds.length)),
        now: _now,
      ),
    );
    for (final BotTournamentGame(:id, :p1, :p2) in _open(next).toList()) {
      var tournament = _setReady(next.tournament, p2);
      if (p1 != BotTournament.me) {
        tournament = _setReady(tournament, p1);
        tournament = TournamentRules.startGame(
          tournament,
          tournament.pairingOf(p1)!,
          id,
        );
      }
      next = next.withTournament(tournament);
    }
    return next;
  }

  static Tournament _setReady(Tournament tournament, int player) =>
      TournamentRules.setReady(
        tournament,
        player,
        round: tournament.rounds.length - 1,
        game: tournament.pairingOf(player)!.game,
        now: _now,
      );
}
