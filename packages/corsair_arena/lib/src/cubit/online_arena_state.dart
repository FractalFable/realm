import 'package:meta/meta.dart';

import 'arena_game.dart';

/// What the online arena shows.
@immutable
sealed class OnlineArenaState {
  const OnlineArenaState();
}

/// The first answer of the server is on its way.
final class OnlineArenaLoading extends OnlineArenaState {
  /// Creates an [OnlineArenaLoading].
  const OnlineArenaLoading();
}

/// Nobody is signed in.
final class OnlineArenaSignedOut extends OnlineArenaState {
  /// Creates an [OnlineArenaSignedOut].
  const OnlineArenaSignedOut();
}

/// There is nothing to show, because of [message].
final class OnlineArenaFailure extends OnlineArenaState {
  /// Creates an [OnlineArenaFailure].
  const OnlineArenaFailure(this.message);

  /// What went wrong, for the player.
  final String message;
}

/// What the server says about the player's run.
final class OnlineArenaReady extends OnlineArenaState {
  /// Creates an [OnlineArenaReady].
  const OnlineArenaReady({
    this.view,
    this.best,
    this.isLost = false,
    this.waited,
    this.matchId,
    this.isBusy = false,
    this.problem,
  });

  /// The run, or `null` if the player has none.
  final ArenaView? view;

  /// The most matches that the player has won in one online run.
  final int? best;

  /// Whether the last run cannot go on, because the server has other cards.
  final bool isLost;

  /// How long the player has waited for an opponent, or `null` if they do not.
  final Duration? waited;

  /// The match of the run that goes on now.
  final String? matchId;

  /// Whether something that the player did is on its way.
  final bool isBusy;

  /// Why the last thing did not work.
  final String? problem;

  /// This state with another [problem], or while something [isBusy].
  OnlineArenaReady copyWith({required bool isBusy, required String? problem}) =>
      OnlineArenaReady(
        view: switch (view) {
          null => null,
          final view => ArenaView(
            id: view.id,
            run: view.run,
            leaders: view.leaders,
            offer: view.offer,
            best: view.best,
            isBusy: isBusy,
          ),
        },
        best: best,
        isLost: isLost,
        waited: waited,
        matchId: matchId,
        isBusy: isBusy,
        problem: problem,
      );
}
