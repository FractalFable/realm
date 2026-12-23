import 'dart:math';

/// Locks a key for a while after repeated failed sign-ins.
///
/// The fifth failure in a row locks for 30 seconds, and every further one for
/// twice as long, up to 15 minutes. An hour without a failure clears it. So an
/// attacker gets about 4 guesses an hour, and nobody is locked out for good.
///
/// Kept in memory, because each venue runs one server. A restart clears it.
class AttemptLimiter({
  final DateTime Function() clock = DateTime.now,

  /// Beyond this many keys, the one that failed longest ago is dropped.
  final int maxKeys = 100000,
}) {
  static const _freeFailures = 5;
  static const _firstLock = Duration(seconds: 30);
  static const _longestLock = Duration(minutes: 15);
  static const _memory = Duration(hours: 1);

  /// Ordered by the last attempt, oldest first.
  final Map<String, _Failures> _failures = {};

  /// Starts an attempt for [key], or returns `null` while the key is locked.
  ///
  /// It counts as failed from the start, because otherwise many attempts at
  /// once would all get past the limit. Then call [Attempt.succeed] or
  /// [Attempt.cancel] if it did not fail.
  Attempt? begin(String key) {
    final now = clock();
    var entry = _failures.remove(key);
    if (entry != null && !_isRecent(entry, now)) {
      entry = null;
    }
    entry ??= _Failures();
    _failures[key] = entry;
    final lockedUntil = entry.lockedUntil;
    if (lockedUntil != null && now.isBefore(lockedUntil)) {
      return null;
    }
    final previous = entry.last;
    entry
      ..count += 1
      ..last = now
      ..lockedUntil = entry.count < _freeFailures
          ? null
          : now.add(_lockAfter(entry.count));
    _dropOldest(now);
    return Attempt._(this, key, entry, previous, now, entry.lockedUntil);
  }

  /// Forgets every failure of [key].
  void clear(String key) => _failures.remove(key);

  /// The second check covers a clock that was set back.
  bool _isRecent(_Failures entry, DateTime now) =>
      now.difference(entry.last).abs() < _memory;

  static Duration _lockAfter(int count) {
    final doublings = min(count - _freeFailures, 10);
    final lock = _firstLock * (1 << doublings);
    return lock < _longestLock ? lock : _longestLock;
  }

  void _dropOldest(DateTime now) {
    while (_failures.isNotEmpty) {
      final MapEntry(:key, :value) = _failures.entries.first;
      if (_failures.length <= maxKeys && _isRecent(value, now)) {
        return;
      }
      _failures.remove(key);
    }
  }
}

/// One sign-in attempt that an [AttemptLimiter] let through.
class Attempt._(
  final AttemptLimiter _limiter,
  final String _key,
  final _Failures _entry,
  final DateTime _previous,
  final DateTime _started,
  final DateTime? _lock,
) {
  /// Whether this attempt was one failure too many, unless it succeeds.
  bool get hasLocked => _lock != null;

  /// The password was right, so earlier failures no longer matter.
  void succeed() {
    if (identical(_limiter._failures[_key], _entry)) {
      _limiter.clear(_key);
    }
  }

  /// The password was never checked, for example because the server was busy.
  void cancel() {
    _entry.count -= 1;
    if (_entry.count == 0) {
      // Or made-up accounts could push out the ones that are locked.
      succeed();
      return;
    }
    if (_entry.last == _started) {
      _entry.last = _previous;
    }
    // Leave a lock that another attempt has set since then.
    if (_entry.lockedUntil == _lock) {
      _entry.lockedUntil = null;
    }
  }
}

class _Failures {
  int count = 0;
  DateTime last = DateTime.utc(0);
  DateTime? lockedUntil;
}
