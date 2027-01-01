import 'dart:async';

import 'package:corsair_core/corsair_core.dart';

/// Plays nothing until the test says who wins, which is always `p1`.
class HeldPairPlayer implements PairPlayer {
  /// What was asked for last.
  List<MatchPair> asked = [];
  final Set<int> _answered = {};
  StreamController<(int, MatchupRecord)>? _results;
  bool isClosed = false;

  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) {
    asked = pairs;
    _answered.clear();
    return (_results = StreamController()).stream;
  }

  /// Ends the game at [index] of [asked].
  void answer(int index) {
    if (isClosed || !_answered.add(index)) {
      return;
    }
    _results!.add((index, const MatchupRecord(winsGoingFirst: 1)));
    if (_answered.length == asked.length) {
      unawaited(_results!.close());
    }
  }

  /// Ends all games that were asked for.
  void answerAll() {
    for (var i = 0; i < asked.length; i++) {
      answer(i);
    }
  }

  /// Breaks the games that were asked for.
  void fail() => _results!.addError(StateError('No bot can play this.'));

  @override
  void close() => isClosed = true;
}
