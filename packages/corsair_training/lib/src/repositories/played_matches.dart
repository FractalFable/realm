// realm-allow-unused-file: the page with the weak spots uses it, in the next PR.

import 'package:corsair_core/corsair_core.dart';

/// The matches against the bot that this device knows. The app gives them,
/// because features do not import each other.
abstract interface class PlayedMatches {
  /// How each ended, also those without a log.
  List<PlayedResult> results();

  /// Which ones still have a log, from the oldest to the newest.
  List<String> get ids;

  /// The log of a match, or `null` if there is none.
  MatchRecord? load(String id);
}

/// Reviews matches beside the app, until it is closed.
typedef MoveReviewer = ({
  /// What a player did, or only the decisions at some `steps`.
  Future<List<ReviewedMove>> Function(
    ReplayRecord record,
    PlayerSeat seat, {
    List<int>? steps,
  })
  review,
  void Function() close,
});

/// Opens a [MoveReviewer] for matches with the cards of a catalog.
typedef OpenMoveReviewer = MoveReviewer Function(CardCatalog catalog);
