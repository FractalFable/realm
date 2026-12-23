import 'dart:async';
import 'dart:collection';
import 'dart:io';

/// Lets only a few password hashes run at once, so that sign-in attempts can
/// never use up a small server.
class HashQueue({
  int? concurrency,
  final Duration maxWait = const Duration(seconds: 10),
}) {
  this {
    if (_concurrency < 1) {
      throw ArgumentError.value(concurrency, 'concurrency', 'Must be >= 1.');
    }
  }

  static const _maxWaiting = 16;

  /// Places in the queue that only trusted work can take.
  static const _reserved = 4;
  static const _maxPerClient = 4;

  /// On one or two cores, a second hash at once only makes both slower.
  final int _concurrency =
      concurrency ?? (Platform.numberOfProcessors > 2 ? 2 : 1);

  final Queue<_Waiter> _trusted = Queue();
  final Queue<_Waiter> _others = Queue();
  final Map<String, int> _perClient = {};
  int _running = 0;

  /// Runs [task] when it is its turn, and returns its result.
  ///
  /// Leave out [client] for someone the server already knows. They go first.
  /// For anyone else it is their address, which can have 4 tasks at a time.
  ///
  /// Throws a [ServerBusyException], without running [task], if the queue is
  /// full or the turn does not come within [maxWait].
  Future<T> run<T>(Future<T> Function() task, {String? client}) async {
    if (client != null && (_perClient[client] ?? 0) >= _maxPerClient) {
      throw const ServerBusyException();
    }
    if (client != null) {
      _perClient[client] = (_perClient[client] ?? 0) + 1;
    }
    try {
      await _takeTurn(client == null ? _trusted : _others);
      try {
        return await task();
      } finally {
        _passTurn();
      }
    } finally {
      if (client != null) {
        final left = _perClient[client]! - 1;
        left == 0 ? _perClient.remove(client) : _perClient[client] = left;
      }
    }
  }

  Future<void> _takeTurn(Queue<_Waiter> queue) async {
    if (_running < _concurrency) {
      _running++;
      return;
    }
    final limit = queue == _trusted ? _maxWaiting : _maxWaiting - _reserved;
    if (_trusted.length + _others.length >= limit) {
      throw const ServerBusyException();
    }
    final waiter = _Waiter();
    queue.add(waiter);
    final timer = Timer(maxWait, () {
      queue.remove(waiter);
      waiter.completeError(const ServerBusyException());
    });
    try {
      await waiter.future;
    } finally {
      timer.cancel();
    }
  }

  /// Hands the turn to the next one waiting, or gives it back.
  void _passTurn() {
    for (final queue in [_trusted, _others]) {
      if (queue.isNotEmpty) {
        // Off the queue, so its timer must not fail it any more.
        queue.removeFirst().complete();
        return;
      }
    }
    _running--;
  }
}

/// There are too many sign-in attempts right now. Trying again later helps.
class const ServerBusyException() implements Exception;

class _Waiter {
  final Completer<void> _completer = Completer();

  Future<void> get future => _completer.future;

  void complete() => _completer.complete();

  void completeError(Object error) {
    if (!_completer.isCompleted) {
      _completer.completeError(error);
    }
  }
}
