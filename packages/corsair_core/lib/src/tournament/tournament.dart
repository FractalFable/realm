// realm-allow-unused-file: the server's side of tournaments comes in the next PR.
import 'package:meta/meta.dart';

/// Somebody who plays in a [Tournament]. Who it is, only the server knows.
@immutable
class const TournamentPlayer({
  /// Their number in this tournament.
  required final int number,

  /// Decides between players who are equal in everything else.
  required final int lot,

  /// Whether they no longer play.
  final bool isOut = false,

  /// How many games in a row they did not come to.
  final int missed = 0,
}) {
  /// Decodes what [toJson] wrote.
  factory TournamentPlayer.fromJson(Map<String, Object?> json) =>
      TournamentPlayer(
        number: json['number']! as int,
        lot: json['lot']! as int,
        isOut: json['isOut']! as bool,
        missed: json['missed']! as int,
      );

  /// This player with other values.
  TournamentPlayer copyWith({bool? isOut, int? missed}) => TournamentPlayer(
    number: number,
    lot: lot,
    isOut: isOut ?? this.isOut,
    missed: missed ?? this.missed,
  );

  /// Encodes this player to JSON.
  Map<String, Object?> toJson() => {
    'number': number,
    'lot': lot,
    'isOut': isOut,
    'missed': missed,
  };
}

/// Two players who meet in a round, or one who has a bye.
@immutable
class TournamentPairing {
  /// Creates a [TournamentPairing].
  TournamentPairing({
    required this.first,
    required this.second,
    this.firstWins = 0,
    this.secondWins = 0,
    this.game = 1,
    Set<int> ready = const {},
    this.since,
    this.matchId,
    this.lastLoser,
    this.winner,
    this.isOver = false,
  }) : ready = Set.unmodifiable(ready);

  /// Decodes what [toJson] wrote.
  factory TournamentPairing.fromJson(Map<String, Object?> json) =>
      TournamentPairing(
        first: json['first']! as int,
        second: json['second'] as int?,
        firstWins: json['firstWins']! as int,
        secondWins: json['secondWins']! as int,
        game: json['game']! as int,
        ready: (json['ready']! as List<Object?>).cast<int>().toSet(),
        since: switch (json['since']) {
          final String at => DateTime.parse(at).toUtc(),
          _ => null,
        },
        matchId: json['matchId'] as String?,
        lastLoser: json['lastLoser'] as int?,
        winner: json['winner'] as int?,
        isOver: json['isOver']! as bool,
      );

  /// The number of a player. In the bracket, the one who was higher in the
  /// standings.
  final int first;

  /// The number of the other one, or `null` for a bye.
  final int? second;

  /// Games that [first] has won.
  final int firstWins;

  /// Games that [second] has won.
  final int secondWins;

  /// Which game is next or goes on. One that has to be played again gets a new
  /// number, too.
  final int game;

  /// Who is ready for the next game.
  final Set<int> ready;

  /// Since when the players can get ready for it.
  final DateTime? since;

  /// The match on the server while a game goes on.
  final String? matchId;

  /// Who lost the last game, if it was played.
  final int? lastLoser;

  /// Who won, once this [isOver]. Then `null` means that both lost.
  final int? winner;

  /// Whether nothing more is played here.
  final bool isOver;

  /// Whether [first] has nobody to play against.
  bool get isBye => second == null;

  /// Whether [player] is one of the two.
  bool has(int player) => player == first || player == second;

  /// Who plays against [player], or `null` if nobody does.
  int? opponentOf(int player) => player == first ? second : first;

  /// Games that [player] has won.
  int winsOf(int player) => player == first ? firstWins : secondWins;

  /// This pairing after a game that [player] won.
  TournamentPairing wonBy(int player) => copyWith(
    firstWins: firstWins + (player == first ? 1 : 0),
    secondWins: secondWins + (player == second ? 1 : 0),
  );

  /// This pairing with [winner], or without one if both lost.
  TournamentPairing over(int? winner) => TournamentPairing(
    first: first,
    second: second,
    firstWins: firstWins,
    secondWins: secondWins,
    game: game,
    winner: winner,
    isOver: true,
  );

  /// This pairing when the players can get ready for another game.
  TournamentPairing nextGame(DateTime now, {int? lastLoser}) =>
      TournamentPairing(
        first: first,
        second: second,
        firstWins: firstWins,
        secondWins: secondWins,
        game: game + 1,
        since: now,
        lastLoser: lastLoser,
      );

  /// This pairing with other values.
  TournamentPairing copyWith({
    int? firstWins,
    int? secondWins,
    Set<int>? ready,
    DateTime? since,
    String? matchId,
  }) => TournamentPairing(
    first: first,
    second: second,
    firstWins: firstWins ?? this.firstWins,
    secondWins: secondWins ?? this.secondWins,
    game: game,
    ready: ready ?? this.ready,
    since: since ?? this.since,
    matchId: matchId ?? this.matchId,
    lastLoser: lastLoser,
    winner: winner,
    isOver: isOver,
  );

  /// Encodes this pairing to JSON.
  Map<String, Object?> toJson() => {
    'first': first,
    'second': ?second,
    'firstWins': firstWins,
    'secondWins': secondWins,
    'game': game,
    'ready': ready.toList(),
    'since': ?since?.toUtc().toIso8601String(),
    'matchId': ?matchId,
    'lastLoser': ?lastLoser,
    'winner': ?winner,
    'isOver': isOver,
  };
}

/// What is played at the same time.
@immutable
class TournamentRound {
  /// Creates a [TournamentRound].
  TournamentRound({
    required this.isBracket,
    required List<TournamentPairing> pairings,
  }) : pairings = List.unmodifiable(pairings);

  /// Decodes what [toJson] wrote.
  factory TournamentRound.fromJson(Map<String, Object?> json) =>
      TournamentRound(
        isBracket: json['isBracket']! as bool,
        pairings: [
          for (final raw in json['pairings']! as List<Object?>)
            TournamentPairing.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// Whether losers are out. Otherwise it is one of the Swiss rounds.
  final bool isBracket;

  /// Its tables in order, a bye last. In the bracket, the winners of the first
  /// two meet next, then those of the third and fourth, and so on.
  final List<TournamentPairing> pairings;

  /// Whether every pairing has its result.
  bool get isOver => pairings.every((pairing) => pairing.isOver);

  /// Encodes this round to JSON.
  Map<String, Object?> toJson() => {
    'isBracket': isBracket,
    'pairings': [for (final pairing in pairings) pairing.toJson()],
  };
}

/// A tournament from its first round to its winner: Swiss rounds, in which
/// everybody plays on, and then perhaps a bracket of the best.
/// `TournamentRules` says how it goes on.
@immutable
class Tournament {
  /// Creates a [Tournament].
  Tournament({
    required List<TournamentPlayer> players,
    required this.swissRounds,
    required this.bracketSize,
    List<TournamentRound> rounds = const [],
    List<int> seeds = const [],
    this.isOver = false,
  }) : players = List.unmodifiable(players),
       rounds = List.unmodifiable(rounds),
       seeds = List.unmodifiable(seeds);

  /// Decodes what [toJson] wrote.
  factory Tournament.fromJson(Map<String, Object?> json) => Tournament(
    players: [
      for (final raw in json['players']! as List<Object?>)
        TournamentPlayer.fromJson(Map<String, Object?>.from(raw! as Map)),
    ],
    swissRounds: json['swissRounds']! as int,
    bracketSize: json['bracketSize']! as int,
    rounds: [
      for (final raw in json['rounds']! as List<Object?>)
        TournamentRound.fromJson(Map<String, Object?>.from(raw! as Map)),
    ],
    seeds: (json['seeds']! as List<Object?>).cast<int>(),
    isOver: json['isOver']! as bool,
  );

  /// Everybody who began it.
  final List<TournamentPlayer> players;

  /// How many Swiss rounds there are. Said before the first one, and never
  /// changed.
  final int swissRounds;

  /// How many of the best play the bracket, or 0 without one.
  final int bracketSize;

  /// The rounds so far. The last one is the current one.
  final List<TournamentRound> rounds;

  /// Who plays the bracket, the best one first. Empty before it.
  final List<int> seeds;

  /// Whether nothing more is played.
  final bool isOver;

  /// The player with [number].
  TournamentPlayer player(int number) =>
      players.firstWhere((player) => player.number == number);

  /// The pairing of [player] in the current round, or `null` if there is none.
  TournamentPairing? pairingOf(int player) => rounds.lastOrNull?.pairings
      .where((pairing) => pairing.has(player))
      .firstOrNull;

  /// This tournament with other values.
  Tournament copyWith({
    List<TournamentPlayer>? players,
    List<TournamentRound>? rounds,
    List<int>? seeds,
    bool? isOver,
  }) => Tournament(
    players: players ?? this.players,
    swissRounds: swissRounds,
    bracketSize: bracketSize,
    rounds: rounds ?? this.rounds,
    seeds: seeds ?? this.seeds,
    isOver: isOver ?? this.isOver,
  );

  /// Encodes this tournament to JSON.
  Map<String, Object?> toJson() => {
    'players': [for (final player in players) player.toJson()],
    'swissRounds': swissRounds,
    'bracketSize': bracketSize,
    'rounds': [for (final round in rounds) round.toJson()],
    'seeds': seeds,
    'isOver': isOver,
  };
}
