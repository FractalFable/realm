import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_web_worker/background.dart';

import 'play_pairs.dart';

/// Each worker keeps a copy of all cards, so a computer with very many cores
/// does not get one for each.
const _maxWorkers = 24;

/// Something that plays many matches with the cards of [catalog] as fast as
/// this device can: on all cores but one, which the app itself needs, or on up
/// to [most].
PairPlayer openPairPlayer(CardCatalog catalog, {int most = _maxWorkers}) {
  // One text for all of them.
  final cards = [jsonEncode(catalog)];
  return PooledPairPlayer(catalog, [
    for (var i = 0; i < (processorCount - 1).clamp(1, most); i++)
      _BackgroundWorker(cards),
  ]);
}

class _BackgroundWorker implements PairWorker {
  _BackgroundWorker(List<String> cards)
    : _thread = openBackground(
        playPairs,
        script: 'packages/corsair_meta/assets/match_worker.js',
        start: cards,
        // One that says nothing at all must not keep the others waiting. A
        // match may take longer.
        startWithin: const Duration(seconds: 30),
      );

  final BackgroundThread _thread;

  @override
  Future<void> start() => _orLost(_thread.ready);

  @override
  Future<MatchupRecord> play(MatchPair pair) =>
      _orLost(_thread.ask(pair).single.then(MatchupRecord.fromJson));

  Future<T> _orLost<T>(Future<T> work) async {
    try {
      return await work;
    } on BackgroundLost catch (lost) {
      throw PairWorkerLost(lost.reason);
    }
  }

  @override
  void close() => _thread.close();
}
