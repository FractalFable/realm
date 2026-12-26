import 'package:meta/meta.dart';

import '../rng.dart';
import '../simulation/match_simulation.dart' show simulationSeed;

/// What waits at a place on the map.
enum VoyagePlace {
  /// A normal opponent.
  fight,

  /// A stronger opponent with a treasure.
  elite,

  /// The last opponent of a sea.
  boss,

  /// A story with a choice.
  encounter,

  /// Cards, treasures, and services for gold.
  market,

  /// A rest: win back a life, or improve the deck.
  harbor,

  /// A treasure without a fight.
  treasure,
}

/// The places of one sea, in rows from the start to the boss.
@immutable
class const VoyageMap(final List<List<VoyagePlace>> rows) {
  /// The map of sea number [sea] in the voyage with [seed]. Always the same.
  factory VoyageMap.of({required int seed, required int sea}) {
    var rng = SeededRng(simulationSeed(seed, 7000 + sea));
    int roll(int max) {
      final (value, next) = rng.nextInt(max);
      rng = next;
      return value;
    }

    return VoyageMap([
      for (final options in _rows)
        () {
          final (shuffled, next) = rng.shuffle(options);
          rng = next;
          final width = options.length <= 2 ? options.length : 2 + roll(2);
          return List<VoyagePlace>.unmodifiable(shuffled.take(width));
        }(),
    ]);
  }

  /// What each row can have. A row shows two or three of its places, so nobody
  /// has to fight more than they like, and nobody can avoid every fight.
  static const List<List<VoyagePlace>> _rows = [
    [.fight, .fight],
    [.fight, .encounter, .fight],
    [.market, .fight, .encounter],
    [.elite, .fight, .treasure],
    [.fight, .market, .encounter],
    [.elite, .fight, .fight],
    [.harbor],
    [.boss],
  ];

  /// How many rows each sea has.
  static int get length => _rows.length;

  /// The places in row [row] that a player can go to from [column] in the row
  /// before, or all of them at the start of a sea.
  List<int> nextFrom(int row, int? column) => [
    for (var next = 0; next < rows[row].length; next++)
      if (column == null || row == 0 || isLinked(row, column, next)) next,
  ];

  /// Whether a way leads from [from], in the row before [row], to [to].
  bool isLinked(int row, int from, int to) =>
      (positionOf(row - 1, from) - positionOf(row, to)).abs() < 0.35;

  /// Where a place is between the left (0) and the right (1) edge.
  double positionOf(int row, int column) => (column + 0.5) / rows[row].length;
}
