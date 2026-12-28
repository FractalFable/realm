import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// The results of the player, and whether those of online matches are there.
@immutable
sealed class ResultsState {
  const ResultsState(this.results);

  /// The matches that are known, the newest first.
  final List<PlayedResult> results;
}

/// The server has not answered yet, so [results] are only those on the device.
final class ResultsLoading extends ResultsState {
  /// Creates a [ResultsLoading].
  const ResultsLoading([super.results = const []]);
}

/// These are all [results].
final class ResultsReady extends ResultsState {
  /// Creates a [ResultsReady].
  const ResultsReady(super.results, {required this.isSignedIn});

  /// Whether online matches are among them, if there are any.
  final bool isSignedIn;
}

/// The online matches are missing in [results].
final class ResultsIncomplete extends ResultsState {
  /// Creates a [ResultsIncomplete].
  const ResultsIncomplete(super.results, {required this.message});

  /// Why, for the player.
  final String message;
}
