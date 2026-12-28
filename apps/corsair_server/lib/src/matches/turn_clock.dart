import 'package:corsair_core/corsair_core.dart';

/// Counts how long each player of a match has thought in the current turn.
///
/// Both have [perTurn] in every turn, also in that of the opponent, for blocks
/// and Counters. Only the time of the player whose move it is runs.
final class TurnClock(
  final Duration perTurn, {

  /// What a player gets at least whenever the match comes back to them, so that
  /// nobody loses before they can react.
  final Duration atLeast = const Duration(seconds: 20),
}) {
  final Map<PlayerSeat, Duration> _left = {};
  int? _turnNumber;
  PlayerSeat? _seat;
  DateTime? _since;

  /// Whose time runs, or `null` before the start and after the end.
  PlayerSeat? get seat => _seat;

  /// Goes on with [state], which the match has reached at [now].
  ///
  /// Without a new move, nothing changes for the player whose time runs.
  void follow(GameState state, DateTime now) {
    if (_seat case final seat?) {
      _left[seat] = leftAt(now);
    }
    if (state.turnNumber != _turnNumber) {
      _turnNumber = state.turnNumber;
      _left.clear();
      _seat = null;
    }
    final next = state.waitsFor;
    if (next != null && next != _seat) {
      final left = _left[next] ?? perTurn;
      _left[next] = left < atLeast && atLeast < perTurn ? atLeast : left;
    }
    _seat = next;
    _since = now;
  }

  /// How long the player whose time runs may still take, never less than zero.
  Duration leftAt(DateTime now) {
    final (seat, since) = (_seat, _since);
    if (seat == null || since == null) {
      return Duration.zero;
    }
    final passed = now.difference(since);
    final left = _left[seat]! - (passed.isNegative ? Duration.zero : passed);
    return left.isNegative ? Duration.zero : left;
  }
}
