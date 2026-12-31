import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';

/// What the pages with the tournaments show.
@immutable
sealed class TournamentsState {
  const TournamentsState();
}

/// The first answer of the server is on its way.
final class const TournamentsLoading() extends TournamentsState;

/// Nobody is signed in.
final class const TournamentsSignedOut() extends TournamentsState;

/// There is nothing to show, because of [message].
final class const TournamentsFailure(
  /// What went wrong, for the player.
  final String message,
) extends TournamentsState;

/// All about a tournament, and when the server said so.
@immutable
class const SeenTournament({
  required final TournamentDto tournament,

  /// By the clock of this device.
  required final DateTime at,
}) {
  /// How long the players of [pairing] still have at [now], on the clock of
  /// this device, to get ready for their game.
  Duration timeToGetReady(TournamentPairing pairing, DateTime now) {
    final since = pairing.since ?? tournament.now;
    final left =
        TournamentRules.timeToGetReady -
        tournament.now.difference(since) -
        now.difference(at);
    return left.isNegative ? Duration.zero : left;
  }
}

/// What the server says about the tournaments.
final class const TournamentsReady({
  /// Those that go on, and then the last ones that are finished.
  required final List<TournamentSummaryDto> tournaments,

  /// The one in which the player plays, or will.
  final SeenTournament? mine,

  /// The one on the page, unless it is [mine] or has not come yet.
  final SeenTournament? shown,

  /// The ID of the one on the page, if it is not there.
  final String? missingId,

  /// Whether something that the player did is on its way.
  final bool isBusy = false,

  /// Why the last thing did not work.
  final String? problem,
}) extends TournamentsState {
  /// The one with [id], if it is known.
  SeenTournament? tournament(String id) => [
    mine,
    shown,
  ].nonNulls.where((seen) => seen.tournament.id == id).firstOrNull;

  /// The player's game for which they have to get ready, or have done so while
  /// their opponent has not.
  // realm-allow-unused: the pages come in the next PRs.
  TournamentPairing? get dueGame => switch (mine?.tournament.myPairing) {
    final pairing? when pairing.matchId == null => pairing,
    _ => null,
  };

  /// This state with another [problem], or while something [isBusy].
  TournamentsReady copyWith({required bool isBusy, required String? problem}) =>
      TournamentsReady(
        tournaments: tournaments,
        mine: mine,
        shown: shown,
        missingId: missingId,
        isBusy: isBusy,
        problem: problem,
      );
}
