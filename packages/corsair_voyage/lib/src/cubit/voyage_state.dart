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
    this.replacesRun = false,
  });

  /// Of the voyage that then starts.
  final int seed;

  /// Whom the player can choose.
  final List<CardDefinition> leaders;

  /// Whether the device keeps a voyage that needs other cards than these, which
  /// a new one replaces.
  final bool replacesRun;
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
