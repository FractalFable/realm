import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../json_fields.dart';

/// How often one Leader beat another when people played.
typedef RealRecord = ({double winRate, int matches});

/// Win rates of real matches between Leaders, which a card pack can bring to
/// set the simulation right.
@immutable
class RealResults {
  const RealResults._(this.source, this._records);

  factory RealResults.fromJson(Object? json) {
    final fields = JsonFields(json, 'the results');
    final records = <(String, String), RealRecord>{};
    for (final row in fields.list('matchups')) {
      switch (row) {
        case [
              final String leader,
              final String opponent,
              final num percent,
              final int matches,
            ]
            when percent >= 0 && percent <= 100 && matches > 0:
          final a = normalizeBaseCardId(leader);
          final b = normalizeBaseCardId(opponent);
          if (a == b) {
            fields.refuse('matchups', 'has $a against itself.');
          }
          if (records.containsKey((a, b)) || records.containsKey((b, a))) {
            fields.refuse('matchups', 'has $a against $b twice.');
          }
          records[(a, b)] = (winRate: percent / 100, matches: matches);
        default:
          fields.refuse(
            'matchups',
            'needs two Leaders, a win rate in percent, and a number of '
                'matches in each row.',
          );
      }
    }
    final source = fields.text('source');
    fields.done();
    return RealResults._(source, Map.unmodifiable(records));
  }

  /// Where the numbers come from, and from when, in words for players.
  final String source;

  final Map<(String, String), RealRecord> _records;

  /// How often people win with [leader] against [opponent], if that is known.
  RealRecord? matchup(String leader, String opponent) {
    final a = normalizeBaseCardId(leader);
    final b = normalizeBaseCardId(opponent);
    if (_records[(a, b)] case final known?) {
      return known;
    }
    return switch (_records[(b, a)]) {
      (:final winRate, :final matches) => (
        winRate: 1 - winRate,
        matches: matches,
      ),
      null => null,
    };
  }

  Map<String, Object?> toJson() => {
    'source': source,
    'matchups': [
      for (final MapEntry(key: (leader, opponent), :value) in _records.entries)
        [leader, opponent, (value.winRate * 1000).round() / 10, value.matches],
    ],
  };
}
