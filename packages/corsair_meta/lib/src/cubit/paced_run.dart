import 'package:corsair_core/corsair_core.dart';

/// Time that is left once [done] of [total] matches are played, or `null` while
/// nobody can tell.
typedef TimeLeft = Duration? Function(int done, int total);

/// Follows one simulation at a time to its end, with news a few times per
/// second, which is as often as a screen can use them.
class PacedRun {
  PacedRun(this._open);

  final PairPlayer Function() _open;

  /// Plays the matches of the current run. Each run has its own, so that
  /// closing it stops the run at once and frees the memory of its workers.
  PairPlayer? _player;

  /// Ends the run, if there is one. It gives no more news.
  void stop() {
    _player?.close();
    _player = null;
  }

  /// Stops the run before, and hands the steps of a new one to [show]: those
  /// that are [isImportant], the last one, and some of the others.
  ///
  /// Returns whether this run came to its own end, and not [stop] or another
  /// one. Fails if a match does.
  Future<bool> follow<T extends Object>(
    Stream<T> Function(PairPlayer player) steps,
    void Function(T step, TimeLeft timeLeft) show, {
    bool Function(T step)? isImportant,
  }) async {
    stop();
    final clock = Stopwatch()..start();
    Duration? timeLeft(int done, int total) =>
        done == 0 || clock.elapsedMilliseconds < 1000
        ? null
        : clock.elapsed * ((total - done) / done);

    final sinceNews = Stopwatch()..start();
    T? unseen;
    PairPlayer? player;
    try {
      player = _player = _open();
      await for (final step in steps(player)) {
        if (player != _player) {
          return false;
        }
        if ((isImportant?.call(step) ?? false) ||
            sinceNews.elapsedMilliseconds >= 250) {
          sinceNews.reset();
          unseen = null;
          show(step, timeLeft);
        } else {
          unseen = step;
        }
      }
      if (player != _player) {
        return false;
      }
      if (unseen case final step?) {
        show(step, timeLeft);
      }
      stop();
      return true;
    } on PairPlayerClosed {
      return false;
    } on Object {
      if (player != _player) {
        return false;
      }
      stop();
      rethrow;
    }
  }
}
