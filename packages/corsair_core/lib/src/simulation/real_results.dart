import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../json_fields.dart';

/// How often one Leader beat another when people played.
typedef RealRecord = ({double winRate, int matches});

/// Win rates of real matches between Leaders, which a card pack can bring to
/// set the simulation right.
@immutable
class RealResults {
  const RealResults._(this.source, this._records, this._simulated);

  factory RealResults.fromJson(Object? json) {
    final fields = JsonFields(json, 'the results');
    final source = fields.text('source');
    final records = _read(fields, 'matchups');
    final simulated = _read(fields, 'simulated');
    fields.done();
    return RealResults._(source, records, simulated);
  }

  static Map<(String, String), RealRecord> _read(
    JsonFields fields,
    String key,
  ) {
    final records = <(String, String), RealRecord>{};
    for (final row in fields.list(key)) {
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
            fields.refuse(key, 'has $a against itself.');
          }
          if (records.containsKey((a, b)) || records.containsKey((b, a))) {
            fields.refuse(key, 'has $a against $b twice.');
          }
          records[(a, b)] = (winRate: percent / 100, matches: matches);
        default:
          fields.refuse(
            key,
            'needs two Leaders, a win rate in percent, and a number of '
            'matches in each row.',
          );
      }
    }
    return Map.unmodifiable(records);
  }

  /// Where the numbers come from, and from when, in words for players.
  final String source;

  final Map<(String, String), RealRecord> _records;

  /// The same matchups as the bot of the pack plays them, or empty if nobody
  /// has tried. They show how far to trust that bot.
  final Map<(String, String), RealRecord> _simulated;

  /// How far a simulated win rate is from the real one on average, from 0 to 1,
  /// or `null` if that is unknown.
  double? get simulationError => _error((simulated) => simulated);

  /// Like [simulationError], for somebody who expects every match to be even.
  /// While this is lower, the simulation is no forecast.
  double? get evenError => _error((_) => 0.5);

  double? _error(double Function(double simulated) guess) {
    final errors = [
      for (final MapEntry(key: (a, b), :value) in _simulated.entries)
        if (matchup(a, b) case (:final winRate, matches: _))
          (guess(value.winRate) - winRate).abs(),
    ];
    return errors.isEmpty
        ? null
        : errors.fold<double>(0, (sum, e) => sum + e) / errors.length;
  }

  /// How much more often the bot wins with [leader] than people do, against the
  /// same Leaders. Below 0 if it does worse, and `null` if that is unknown.
  double? botAdvantage(String leader) {
    final id = normalizeBaseCardId(leader);
    var sum = 0.0;
    var count = 0;
    for (final MapEntry(key: (a, b), :value) in _simulated.entries) {
      if ((a == id || b == id, matchup(a, b)) case (true, final real?)) {
        sum += (value.winRate - real.winRate) * (a == id ? 1 : -1);
        count++;
      }
    }
    return count == 0 ? null : sum / count;
  }

  /// How many of the real matches [leader] was in. Popular decks have more.
  int matchesOf(String leader) {
    final id = normalizeBaseCardId(leader);
    return _records.entries.fold(
      0,
      (sum, e) =>
          e.key.$1 == id || e.key.$2 == id ? sum + e.value.matches : sum,
    );
  }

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
    'matchups': _write(_records),
    if (_simulated.isNotEmpty) 'simulated': _write(_simulated),
  };

  static List<List<Object>> _write(
    Map<(String, String), RealRecord> records,
  ) => [
    for (final MapEntry(key: (leader, opponent), :value) in records.entries)
      [leader, opponent, (value.winRate * 1000).round() / 10, value.matches],
  ];
}
