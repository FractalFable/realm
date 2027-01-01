import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What the voyage screen shows.
@immutable
sealed class VoyageState {
  const VoyageState();
}

/// The current cards have no Leader with enough cards around it.
final class VoyageUnavailable extends VoyageState {
  /// Creates a [VoyageUnavailable].
  const VoyageUnavailable();
}

/// The player chooses with whom to set out.
final class VoyageChoosing extends VoyageState {
  /// Creates a [VoyageChoosing].
  const VoyageChoosing({
    required this.seed,
    required this.leaders,
    this.beaten = const [],
    this.others = const [],
    this.level = 1,
    this.openLevel = 1,
    this.isSurvival = false,
    this.survived = const {},
    this.replacesRun = false,
    this.isSaved = true,
  });

  /// Of the voyage that then starts.
  final int seed;

  /// The Leaders that the seed offers.
  final List<CardDefinition> leaders;

  /// Leaders that exist only in voyages, and whom the player has beaten.
  final List<CardDefinition> beaten;

  /// All normal Leaders, once the player has won a voyage. Empty until then.
  final List<CardDefinition> others;

  /// How hard the voyage will be.
  final int level;

  /// The hardest level that the player can choose.
  final int openLevel;

  /// Whether the voyage goes on until the last life is lost.
  final bool isSurvival;

  /// The most fights won in one survival run, by its level.
  final Map<int, int> survived;

  /// Whether the device keeps a voyage that needs other cards than these, which
  /// a new one replaces.
  final bool replacesRun;

  /// Whether the device had room to keep what the player has reached.
  final bool isSaved;

  /// Whether the player can set out with the Leader with [id].
  bool offers(String id) => [
    leaders,
    beaten,
    others,
  ].any((some) => some.any((leader) => leader.id == id));

  /// This choice on another [level], or for the other kind of voyage.
  VoyageChoosing on({int? level, bool? isSurvival}) => VoyageChoosing(
    seed: seed,
    leaders: leaders,
    beaten: beaten,
    others: others,
    level: level ?? this.level,
    openLevel: openLevel,
    isSurvival: isSurvival ?? this.isSurvival,
    survived: survived,
    replacesRun: replacesRun,
    isSaved: isSaved,
  );
}

/// The player is on a voyage, or has just ended one.
final class VoyageUnderway extends VoyageState {
  /// Creates a [VoyageUnderway].
  const VoyageUnderway(this.run, {this.isSaved = true});

  /// The voyage.
  final VoyageRun run;

  /// Whether the device had room to keep it.
  final bool isSaved;
}
