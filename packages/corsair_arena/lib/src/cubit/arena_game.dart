import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What the pages of a run show, wherever it is kept: here or on a server.
@immutable
class const ArenaView({
  /// Differs for each run.
  required final String id,
  required final ArenaRun run,

  /// The Leaders to choose from, while there is none.
  final List<CardDefinition> leaders = const [],

  /// The cards to choose from, in the draft and after a match.
  final ArenaOffer? offer,

  /// The most matches that the player has won in one run, or `null`.
  final int? best,

  /// Whether the last run needed cards that are gone, so that this one is new.
  final bool replacesRun = false,

  /// Whether a step is on its way. Until then, the player takes no other.
  final bool isBusy = false,
});

/// What a player can do on the pages of a run.
abstract interface class ArenaGame {
  /// The rules. A run on a server has no seed, so ask an [ArenaView] and not
  /// this what is on offer.
  ArenaEngine get engine;

  /// Takes [step] in the run of [seen], which is what the player saw. It counts
  /// only for that run and that offer.
  void take(ArenaStep step, {required ArenaView seen});

  /// Begins the next run after one that is over.
  void startAgain();
}
