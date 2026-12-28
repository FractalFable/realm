import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// A moment of a solo or goldfish match to which the player can go back once
/// that match is over, to try something else.
@immutable
class const Checkpoint({
  /// The match up to this moment.
  required final ReplayRecord start,

  /// Where this is in the replay of the match that counts. A checkpoint of a try
  /// has the step where the try left that match.
  required final int replayStep,
  required final int turn,

  /// Whose side the player was on. Another try can be from the other side.
  required final ViewerRole viewer,

  /// How much Life each side had.
  required final int p1Life,
  required final int p2Life,
}) {
  /// How much Life [seat] had.
  int lifeOf(PlayerSeat seat) => seat == .p1 ? p1Life : p2Life;

  /// Whether [other] is the same moment, and not only as far into the match.
  bool isSameAs(Checkpoint other) {
    final (mine, theirs) = (start.actions, other.start.actions);
    return viewer.seat == other.viewer.seat &&
        mine.length == theirs.length &&
        [for (final (i, entry) in mine.indexed) identical(entry, theirs[i])]
            .every((isSame) => isSame);
  }
}
