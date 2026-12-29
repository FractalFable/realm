import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What the arena screen shows.
@immutable
sealed class ArenaState {
  const ArenaState();
}

/// The current cards have no Leader with enough cards for a draft.
final class ArenaUnavailable extends ArenaState {
  /// Creates an [ArenaUnavailable].
  const ArenaUnavailable();
}

/// The player is in a run, from the choice of a Leader to its result.
final class ArenaUnderway extends ArenaState {
  /// Creates an [ArenaUnderway].
  const ArenaUnderway(
    this.run, {
    this.best,
    this.replacesRun = false,
    this.isSaved = true,
  });

  /// The run. `ArenaEngine.stageOf` says what comes next in it.
  final ArenaRun run;

  /// The most matches that the player has won in one run, this one included, or
  /// `null` if none has ended yet.
  final int? best;

  /// Whether the device keeps a run that needs other cards than these, which
  /// this one replaces.
  final bool replacesRun;

  /// Whether the device had room to keep all of this.
  final bool isSaved;
}
