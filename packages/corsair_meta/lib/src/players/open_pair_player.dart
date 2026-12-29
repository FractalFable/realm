import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';

/// Each worker keeps a copy of all cards, so a computer with very many cores
/// does not get one for each.
const _maxWorkers = 24;

/// Something that plays many matches with the cards of [catalog] as fast as
/// this device can: on all cores but one, which the app itself needs.
PairPlayer openPairPlayer(CardCatalog catalog) {
  // A text is shared. Anything else would be copied for each worker, and the app
  // could not draw for all that time.
  final cards = jsonEncode(catalog);
  final cores = Platform.numberOfProcessors;
  return PooledPairPlayer(catalog, [
    for (var i = 0; i < math.min(math.max(cores - 1, 1), _maxWorkers); i++)
      _IsolatePairWorker(cards),
  ]);
}

/// Plays in an isolate, which first gets the cards and then one [MatchPair]
/// after the other. All of them travel as JSON, the cards as text.
class _IsolatePairWorker(final String _cards) implements PairWorker {
  final _messages = ReceivePort();
  Isolate? _isolate;
  SendPort? _pairs;
  Completer<Object?>? _answer;
  bool _isClosed = false;
  bool _hasEnded = false;

  @override
  Future<void> start() async {
    final ready = _answer = Completer();
    _messages.listen(_receive);
    final isolate = await Isolate.spawn(
      _playPairs,
      (_messages.sendPort, _cards),
      onExit: _messages.sendPort,
      debugName: 'match worker',
    );
    if (_isClosed) {
      isolate.kill(priority: Isolate.immediate);
      throw const PairWorkerLost('It was closed.');
    }
    _isolate = isolate;
    _pairs = await ready.future as SendPort?;
  }

  void _receive(Object? message) {
    final answer = _answer;
    // The isolate says nothing when it ends.
    _hasEnded = message == null;
    if (answer == null || answer.isCompleted) {
      return;
    }
    if (_hasEnded) {
      answer.completeError(_ended);
    } else {
      answer.complete(message);
    }
  }

  static const _ended = PairWorkerLost('Its isolate ended.');

  @override
  Future<MatchupRecord> play(MatchPair pair) async {
    if (_hasEnded) {
      throw _ended;
    }
    final answer = _answer = Completer();
    _pairs!.send(pair.toJson());
    return switch (await answer.future) {
      final Map<String, Object?> record => MatchupRecord.fromJson(record),
      final error => throw StateError('$error'),
    };
  }

  @override
  void close() {
    _isClosed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _messages.close();
  }
}

/// The program of the isolate. It answers with the port for the pairs, and then
/// each pair with its [MatchupRecord], or with a text if that failed.
void _playPairs((SendPort, String) start) {
  final (app, cards) = start;
  final catalog = CardCatalog.fromJson(
    jsonDecode(cards) as Map<String, Object?>,
  );
  final pairs = ReceivePort();
  app.send(pairs.sendPort);
  pairs.listen((json) {
    try {
      app.send(
        MatchPair.fromJson(json as Map<String, Object?>).play(catalog).toJson(),
      );
    } on Object catch (error, stackTrace) {
      app.send('$error\n$stackTrace');
    }
  });
}
