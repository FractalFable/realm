import 'dart:math';

import 'package:meta/meta.dart';

import 'tournament.dart';

/// How a player stands after the Swiss rounds so far.
@immutable
class const TournamentStanding({
  required final int player,

  /// 3 for each win and each bye.
  required final int points,
  required final int wins,
  required final int losses,
  required final int byes,

  /// How much of what they could win the opponents of the player have won, from
  /// 0 to 1.
  required final double opponentsWinRate,

  /// The same for the opponents of those.
  required final double theirOpponentsWinRate,
});

/// Points for a win or a bye.
const int _pointsPerWin = 3;

/// Nobody counts for less in the win rate of their opponents.
const double _leastWinRate = 1 / 3;

class _Record {
  int wins = 0;
  int losses = 0;
  int byes = 0;
  final List<int> opponents = [];

  int get points => (wins + byes) * _pointsPerWin;

  /// Without byes.
  double get winRate => opponents.isEmpty
      ? _leastWinRate
      : max(_leastWinRate, wins / opponents.length);
}

Map<int, _Record> _recordsOf(Tournament tournament) {
  final records = {
    for (final player in tournament.players) player.number: _Record(),
  };
  for (final round in tournament.rounds) {
    if (round.isBracket) {
      continue;
    }
    for (final pairing in round.pairings) {
      final TournamentPairing(:first, :second, :winner, :isOver) = pairing;
      if (!isOver) {
        continue;
      }
      if (second == null) {
        records[first]!.byes++;
        continue;
      }
      for (final player in [first, second]) {
        final record = records[player]!;
        record.opponents.add(pairing.opponentOf(player)!);
        winner == player ? record.wins++ : record.losses++;
      }
    }
  }
  return records;
}

double _average(Iterable<double> values) => values.isEmpty
    ? _leastWinRate
    : values.reduce((a, b) => a + b) / values.length;

/// The players of [tournament] after its Swiss rounds, the best one first.
///
/// Points decide, then the win rate of the opponents, then that of their
/// opponents, then the lot. Whoever has left is below all who play on.
List<TournamentStanding> standingsOf(Tournament tournament) {
  final records = _recordsOf(tournament);
  final opponents = {
    for (final MapEntry(:key, :value) in records.entries)
      key: _average(value.opponents.map((other) => records[other]!.winRate)),
  };
  final standings = [
    for (final MapEntry(:key, :value) in records.entries)
      TournamentStanding(
        player: key,
        points: value.points,
        wins: value.wins,
        losses: value.losses,
        byes: value.byes,
        opponentsWinRate: opponents[key]!,
        theirOpponentsWinRate: _average(
          value.opponents.map((other) => opponents[other]!),
        ),
      ),
  ];
  final players = {
    for (final player in tournament.players) player.number: player,
  };
  // Sums in another order can differ in the last digits.
  int compareRates(double a, double b) =>
      (a - b).abs() < 1e-9 ? 0 : b.compareTo(a);
  return standings..sort((a, b) {
    final (one, other) = (players[a.player]!, players[b.player]!);
    if (one.isOut != other.isOut) {
      return one.isOut ? 1 : -1;
    }
    for (final order in [
      b.points.compareTo(a.points),
      compareRates(a.opponentsWinRate, b.opponentsWinRate),
      compareRates(a.theirOpponentsWinRate, b.theirOpponentsWinRate),
      one.lot.compareTo(other.lot),
    ]) {
      if (order != 0) {
        return order;
      }
    }
    return a.player.compareTo(b.player);
  });
}

/// Who meets whom in the next Swiss round of [tournament]: at random among
/// those with as many points, and as few as possible for the second time. The bye
/// goes to somebody at the bottom who has had none.
List<(int, int?)> pairSwiss(Tournament tournament, Random random) {
  final records = _recordsOf(tournament);
  final players = [
    for (final player in tournament.players)
      if (!player.isOut) player.number,
  ]..shuffle(random);
  // Sorting may change the order of those who are equal, so they keep a place.
  final place = {for (final (i, player) in players.indexed) player: i};
  players.sort((a, b) {
    final order = records[b]!.points.compareTo(records[a]!.points);
    return order != 0 ? order : place[a]!.compareTo(place[b]!);
  });

  final byes = <int?>[
    if (players.length.isEven)
      null
    else ...[
      ...players.reversed.where((player) => records[player]!.byes == 0),
      ...players.reversed.where((player) => records[player]!.byes > 0),
    ],
  ];
  for (var again = 0; again <= players.length ~/ 2; again++) {
    for (final bye in byes) {
      final pairs = _pair(
        [...players.where((player) => player != bye)],
        haveMet: (a, b) => records[a]!.opponents.contains(b),
        again: again,
      );
      if (pairs != null) {
        return [...pairs, if (bye != null) (bye, null)];
      }
    }
  }
  return const []; // Never: if all may meet again, there is a way.
}

/// Pairs each of [players] with the next one below. [again] pairs can be of two
/// who [haveMet]. Returns `null` if there is no way, or none is found soon.
List<(int, int)>? _pair(
  List<int> players, {
  required bool Function(int a, int b) haveMet,
  required int again,
}) {
  var steps = 0;
  List<(int, int)>? pairRest(List<int> rest, int again) {
    if (rest.isEmpty) {
      return [];
    }
    final first = rest.first;
    for (final other in rest.skip(1)) {
      if (++steps > 5000) {
        return null;
      }
      final isAgain = haveMet(first, other);
      if (isAgain && again == 0) {
        continue;
      }
      final pairs = pairRest([
        ...rest.skip(1).where((player) => player != other),
      ], isAgain ? again - 1 : again);
      if (pairs != null) {
        return [(first, other), ...pairs];
      }
    }
    return null;
  }

  return pairRest(players, again);
}
