import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:ui_web' as ui_web;

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

/// Each worker keeps a copy of all cards, so a computer with very many cores
/// does not get one for each.
const _maxWorkers = 24;

/// Something that plays many matches with the cards of [catalog] as fast as
/// this device can: on all cores but one, which the app itself needs.
PairPlayer openPairPlayer(CardCatalog catalog) {
  final cores = window.navigator.hardwareConcurrency;
  final cards = jsonEncode(catalog).toJS;
  return PooledPairPlayer(catalog, [
    for (var i = 0; i < math.min(math.max(cores - 1, 1), _maxWorkers); i++)
      _WebPairWorker(cards),
  ]);
}

/// Runs `match_worker.dart`.
class _WebPairWorker implements PairWorker {
  _WebPairWorker(this._cards);

  static final String _script = ui_web.assetManager.getAssetUrl(
    'packages/corsair_meta/assets/match_worker.js',
  );

  final JSString _cards;
  Worker? _worker;
  Completer<Map<String, Object?>>? _answer;
  PairWorkerLost? _lost;

  @override
  Future<void> start() async {
    try {
      _worker = Worker(_script.toJS)
        ..onmessage = ((MessageEvent event) {
          final json = jsonDecode((event.data! as JSString).toDart) as Map;
          _answer?.complete(json.cast());
        }).toJS
        ..onerror = ((Event _) => _lose('The browser could not run it.')).toJS;
      // One that says nothing at all must not keep the others waiting.
      final silence = Timer(
        const Duration(seconds: 30),
        () => _lose('It did not answer.'),
      );
      try {
        await _ask(_cards);
      } finally {
        silence.cancel();
      }
    } on Object catch (error) {
      // The matches are still played, so this is the only sign.
      console.error('A match worker did not start: $error'.toJS);
      rethrow;
    }
  }

  void _lose(String reason) {
    if (_isClosed) {
      return;
    }
    final lost = _lost = PairWorkerLost(reason);
    if (_answer case final answer? when !answer.isCompleted) {
      answer.completeError(lost);
    }
  }

  Future<Map<String, Object?>> _ask(JSString message) async {
    if (_lost case final lost?) {
      throw lost;
    }
    final answer = _answer = Completer();
    _worker!.postMessage(message);
    final json = await answer.future;
    if (json['error'] case final String error) {
      throw StateError(error);
    }
    return json;
  }

  @override
  Future<MatchupRecord> play(MatchPair pair) async =>
      MatchupRecord.fromJson(await _ask(jsonEncode(pair).toJS));

  bool _isClosed = false;

  @override
  void close() {
    _isClosed = true;
    _worker?.terminate();
  }
}
