import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../game_state.dart';
import '../planning_bot.dart';
import '../solo_bot.dart';
import 'match_simulation.dart';
import 'pair_player.dart';

/// How one deck did against one other deck.
@immutable
class const MatchupRecord({
  /// Matches won when this deck took the first turn.
  final int winsGoingFirst = 0,
  final int lossesGoingFirst = 0,

  /// Matches won when the other deck took the first turn.
  final int winsGoingSecond = 0,
  final int lossesGoingSecond = 0,

  /// Matches that were stopped without a winner. They count as half a win.
  final int unfinished = 0,

  /// Turns of all matches together.
  final int totalTurns = 0,
}) {
  factory MatchupRecord.fromJson(Map<String, Object?> json) => MatchupRecord(
    winsGoingFirst: json['winsGoingFirst']! as int,
    lossesGoingFirst: json['lossesGoingFirst']! as int,
    winsGoingSecond: json['winsGoingSecond']! as int,
    lossesGoingSecond: json['lossesGoingSecond']! as int,
    unfinished: json['unfinished']! as int,
    totalTurns: json['totalTurns']! as int,
  );

  int get wins => winsGoingFirst + winsGoingSecond;
  int get losses => lossesGoingFirst + lossesGoingSecond;
  int get games => wins + losses + unfinished;

  /// Share of matches won, from 0 to 1, or 0.5 before the first match.
  double get winRate => games == 0 ? 0.5 : (wins + unfinished / 2) / games;

  /// Like [winRate], but a match without a winner is not won. A search needs
  /// this, or it would look for decks whose matches never end.
  double get wonShare => games == 0 ? 0.5 : wins / games;

  /// Share of the finished matches won when this deck took the first turn, from
  /// 0 to 1, or `null` if there are none.
  double? get winRateGoingFirst => _share(winsGoingFirst, lossesGoingFirst);

  /// Like [winRateGoingFirst], for the matches that the other deck started.
  double? get winRateGoingSecond => _share(winsGoingSecond, lossesGoingSecond);

  static double? _share(int wins, int losses) =>
      wins + losses == 0 ? null : wins / (wins + losses);

  double get averageTurns => games == 0 ? 0 : totalTurns / games;

  /// Range that holds the real win rate with 95% confidence (Wilson interval).
  ({double low, double high}) get winRateRange {
    if (games == 0) {
      return (low: 0, high: 1);
    }
    const z = 1.96;
    final n = games;
    final scale = 1 + z * z / n;
    final middle = (winRate + z * z / (2 * n)) / scale;
    final reach =
        z *
        math.sqrt(winRate * (1 - winRate) / n + z * z / (4 * n * n)) /
        scale;
    return (
      low: math.max(0, middle - reach),
      high: math.min(1, middle + reach),
    );
  }

  /// This record with one more [match], in which this deck went first or not.
  MatchupRecord add(SimulatedMatch match, {required bool wentFirst}) {
    final winner = match.winner;
    final won = winner == (wentFirst ? PlayerSeat.p1 : PlayerSeat.p2);
    final lost = winner != null && !won;
    return MatchupRecord(
      winsGoingFirst: winsGoingFirst + (wentFirst && won ? 1 : 0),
      lossesGoingFirst: lossesGoingFirst + (wentFirst && lost ? 1 : 0),
      winsGoingSecond: winsGoingSecond + (!wentFirst && won ? 1 : 0),
      lossesGoingSecond: lossesGoingSecond + (!wentFirst && lost ? 1 : 0),
      unfinished: unfinished + (winner == null ? 1 : 0),
      totalTurns: totalTurns + match.turns,
    );
  }

  /// The matches of this record and those of [other].
  MatchupRecord plus(MatchupRecord other) => MatchupRecord(
    winsGoingFirst: winsGoingFirst + other.winsGoingFirst,
    lossesGoingFirst: lossesGoingFirst + other.lossesGoingFirst,
    winsGoingSecond: winsGoingSecond + other.winsGoingSecond,
    lossesGoingSecond: lossesGoingSecond + other.lossesGoingSecond,
    unfinished: unfinished + other.unfinished,
    totalTurns: totalTurns + other.totalTurns,
  );

  Map<String, Object?> toJson() => {
    'winsGoingFirst': winsGoingFirst,
    'lossesGoingFirst': lossesGoingFirst,
    'winsGoingSecond': winsGoingSecond,
    'lossesGoingSecond': lossesGoingSecond,
    'unfinished': unfinished,
    'totalTurns': totalTurns,
  };

  /// The same matches from the other deck's side.
  MatchupRecord get reversed => MatchupRecord(
    winsGoingFirst: lossesGoingSecond,
    lossesGoingFirst: winsGoingSecond,
    winsGoingSecond: lossesGoingFirst,
    lossesGoingSecond: winsGoingFirst,
    unfinished: unfinished,
    totalTurns: totalTurns,
  );
}

/// A deck of the meta, and how often it is met.
@immutable
class const MetaDeck({
  required final DeckList deck,

  /// Share of players with this deck, relative to the other decks.
  final int weight = 1,
});

/// Matchups between all decks of a meta. A deck is named by its position in
/// [decks], because two decks may have the same name.
@immutable
class MetaReport {
  MetaReport({
    required List<MetaDeck> decks,
    required List<List<MatchupRecord>> records,
    required this.gamesPerMatchup,
  }) : decks = List.unmodifiable(decks),
       _records = [for (final row in records) List.unmodifiable(row)];

  final List<MetaDeck> decks;

  /// Matches that each pair of decks plays when the simulation is complete.
  final int gamesPerMatchup;

  final List<List<MatchupRecord>> _records;

  /// How [deck] did against [opponent]. Empty for a deck against itself, which
  /// is always even.
  MatchupRecord matchup(int deck, int opponent) => _records[deck][opponent];

  /// Matches played so far.
  int get gamesPlayed {
    var games = 0;
    for (var i = 0; i < decks.length; i++) {
      for (var j = i + 1; j < decks.length; j++) {
        games += matchup(i, j).games;
      }
    }
    return games;
  }

  /// Matches played when the simulation is complete.
  int get totalGames =>
      decks.length * (decks.length - 1) ~/ 2 * gamesPerMatchup;

  /// Expected win rate of [deck] against a random player of this meta, who may
  /// have the same deck.
  double winRate(int deck) {
    var sum = 0.0;
    var weights = 0;
    for (var i = 0; i < decks.length; i++) {
      sum += decks[i].weight * matchup(deck, i).winRate;
      weights += decks[i].weight;
    }
    return weights == 0 ? 0.5 : sum / weights;
  }

  /// Expected win rate of [deck] when it takes the first turn, against a random
  /// player of this meta with another deck. `null` before such a match.
  ///
  /// Unlike [winRate], it leaves out the same deck: that matchup is even over
  /// both turn orders, but nobody knows how it goes for the one who starts.
  double? winRateGoingFirst(int deck) =>
      _againstOthers(deck, (record) => record.winRateGoingFirst);

  /// Like [winRateGoingFirst], when the other player takes the first turn.
  double? winRateGoingSecond(int deck) =>
      _againstOthers(deck, (record) => record.winRateGoingSecond);

  double? _againstOthers(int deck, double? Function(MatchupRecord) rateOf) {
    var sum = 0.0;
    var weights = 0;
    for (var i = 0; i < decks.length; i++) {
      if (i == deck) {
        continue;
      }
      if (rateOf(matchup(deck, i)) case final rate?) {
        sum += decks[i].weight * rate;
        weights += decks[i].weight;
      }
    }
    return weights == 0 ? null : sum / weights;
  }

  /// Share of all finished matches that the player with the first turn won, or
  /// `null` if there are none.
  double? get firstTurnWinRate {
    var wins = 0;
    var losses = 0;
    // Each match is in two records, and only one of the two went first.
    for (final record in _records.expand((row) => row)) {
      wins += record.winsGoingFirst;
      losses += record.lossesGoingFirst;
    }
    return MatchupRecord._share(wins, losses);
  }

  /// Positions in [decks], best win rate first.
  List<int> get ranking =>
      [for (var i = 0; i < decks.length; i++) i]..sort((a, b) {
        final byWinRate = winRate(b).compareTo(winRate(a));
        return byWinRate != 0 ? byWinRate : a.compareTo(b);
      });
}

/// Lets every deck of a meta play against every other one.
class MetaSimulator {
  /// Throws [ArgumentError] for fewer than two decks, a deck that is not legal,
  /// a negative weight, or an odd or too small [gamesPerMatchup].
  MetaSimulator({
    required this.catalog,
    required List<MetaDeck> decks,
    this.gamesPerMatchup = 200,
    this.difficulty = .tactical,
    this.effort = const PlanningEffort(),
    this.seed = 1,
    GameFormat? format,
  }) : decks = List.unmodifiable(decks) {
    if (decks.length < 2) {
      throw ArgumentError.value(decks.length, 'decks', 'Need at least two.');
    }
    if (gamesPerMatchup < 2 || gamesPerMatchup.isOdd) {
      throw ArgumentError.value(
        gamesPerMatchup,
        'gamesPerMatchup',
        'Must be even, so that both decks go first equally often.',
      );
    }
    checkMetaDecks(decks, catalog, format: format);
  }

  final CardCatalog catalog;
  final List<MetaDeck> decks;
  final int gamesPerMatchup;
  final BotDifficulty difficulty;

  /// How long the bots think at [BotDifficulty.planning].
  final PlanningEffort effort;
  final int seed;

  /// Plays all matches and gives the report so far after every pair of them.
  /// [player] decides where they are played, and by default that is here.
  ///
  /// All matchups advance together, so an early report is rough but complete.
  Stream<MetaReport> run({PairPlayer? player}) async* {
    final n = decks.length;
    final records = [
      for (var i = 0; i < n; i++) List.filled(n, const MatchupRecord()),
    ];
    final places = [
      for (var i = 0; i < n; i++)
        for (var j = i + 1; j < n; j++) (i, j),
    ];
    final pairs = [
      for (var round = 0; round < gamesPerMatchup ~/ 2; round++)
        for (final (i, j) in places)
          MatchPair(
            deck: decks[i].deck,
            opponent: decks[j].deck,
            seed: simulationSeed(seed, round * n * n + i * n + j),
            difficulty: difficulty,
            effort: effort,
          ),
    ];
    await for (final (played, record)
        in (player ?? LocalPairPlayer(catalog)).play(pairs)) {
      final (i, j) = places[played % places.length];
      records[i][j] = records[i][j].plus(record);
      records[j][i] = records[i][j].reversed;
      yield MetaReport(
        decks: decks,
        records: records,
        gamesPerMatchup: gamesPerMatchup,
      );
    }
  }
}

/// Throws [ArgumentError] if a deck is not legal, or if no deck has a weight.
void checkMetaDecks(
  List<MetaDeck> decks,
  CardCatalog catalog, {
  GameFormat? format,
}) {
  for (final MetaDeck(:deck, :weight) in decks) {
    if (weight < 0) {
      throw ArgumentError.value(weight, 'weight', 'Must not be negative.');
    }
    final issues = validateDeck(deck, catalog, format: format);
    if (issues.isNotEmpty) {
      throw ArgumentError('${deck.name}: ${issues.first.message}');
    }
  }
  if (decks.every((d) => d.weight == 0)) {
    throw ArgumentError('No deck of the meta has a weight.');
  }
}
