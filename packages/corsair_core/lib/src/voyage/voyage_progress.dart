import 'dart:math';

import 'package:meta/meta.dart';

/// The hardest level of a voyage. The first one is 1.
const int maxVoyageLevel = 9;

/// What a player has reached on all voyages so far. It only ever grows.
@immutable
class VoyageProgress {
  /// Creates a [VoyageProgress].
  VoyageProgress({this.won = 0, Set<String> leaders = const {}})
    : leaders = Set.unmodifiable(leaders);

  /// Decodes what [toJson] wrote. Throws if [json] is something else.
  factory VoyageProgress.fromJson(Map<String, Object?> json) => VoyageProgress(
    won: (json['won']! as int).clamp(0, maxVoyageLevel),
    leaders: {...(json['leaders']! as List<Object?>).cast<String>()},
  );

  /// The hardest level on which a voyage was won, or 0 if none was.
  final int won;

  /// IDs of the Leaders that exist only in voyages and were beaten.
  final Set<String> leaders;

  /// The hardest level that is open: the one after [won].
  int get level => min(won + 1, maxVoyageLevel);

  /// All that is in this or in [other].
  VoyageProgress joined(VoyageProgress other) => VoyageProgress(
    won: max(won, other.won),
    leaders: {...leaders, ...other.leaders},
  );

  /// Whether everything in [other] is in this, too.
  bool covers(VoyageProgress other) =>
      won >= other.won && leaders.containsAll(other.leaders);

  /// Encodes this progress to JSON.
  Map<String, Object?> toJson() => {
    'won': won,
    'leaders': [...leaders],
  };
}
