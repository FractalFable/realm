import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../planning_bot.dart';
import '../solo_bot.dart';
import 'match_simulation.dart';
import 'meta_simulator.dart';

/// Two matches with the same shuffles, in which each deck goes first once.
///
/// Simulations are made of these. None needs the result of another, so they
/// can be played in any order and at the same time.
@immutable
class const MatchPair({
  required final DeckList deck,
  required final DeckList opponent,
  required final int seed,
  final BotDifficulty difficulty = .tactical,

  /// How well [opponent] is played, or `null` for as well as [deck].
  final BotDifficulty? opponentDifficulty,

  /// How long the bots think at [BotDifficulty.planning].
  final PlanningEffort effort = const PlanningEffort(),

  /// Whether it is only one match, as at the table: whoever [seed] names says
  /// whether they go first. In its record, only who won means something.
  final bool isSingle = false,
}) {
  factory MatchPair.fromJson(Map<String, Object?> json) => MatchPair(
    deck: DeckList.fromJson((json['deck']! as Map).cast()),
    opponent: DeckList.fromJson((json['opponent']! as Map).cast()),
    seed: json['seed']! as int,
    difficulty: BotDifficulty.fromName(json['difficulty']! as String),
    opponentDifficulty: switch (json['opponentDifficulty']) {
      final String name => BotDifficulty.fromName(name),
      _ => null,
    },
    effort: PlanningEffort(
      guesses: json['guesses']! as int,
      moves: json['moves']! as int,
      answer: (json['answer']! as num).toDouble(),
    ),
    isSingle: json['isSingle']! as bool,
  );

  Map<String, Object?> toJson() => {
    'deck': deck.toJson(),
    'opponent': opponent.toJson(),
    'seed': seed,
    'difficulty': difficulty.name,
    'opponentDifficulty': ?opponentDifficulty?.name,
    'guesses': effort.guesses,
    'moves': effort.moves,
    'answer': effort.answer,
    'isSingle': isSingle,
  };

  /// Plays the matches, with `null` after every move and the record of [deck]
  /// at the end.
  Iterable<MatchupRecord?> steps(CardCatalog catalog) sync* {
    var record = const MatchupRecord();
    for (final isFirst in [true, if (!isSingle) false]) {
      for (final match in simulateMatchSteps(
        catalog,
        first: isFirst ? deck : opponent,
        second: isFirst ? opponent : deck,
        seed: seed,
        difficulty: isFirst ? difficulty : opponentDifficulty ?? difficulty,
        secondDifficulty: isFirst ? opponentDifficulty : difficulty,
        effort: effort,
        choosesOrder: isSingle,
      )) {
        if (match == null) {
          yield null;
        } else {
          record = record.add(match, wentFirst: isFirst);
        }
      }
    }
    yield record;
  }

  /// Plays them at once.
  MatchupRecord play(CardCatalog catalog) => steps(catalog).last!;
}

/// Plays the matches of a simulation. Where and in which order they are played
/// makes no difference to their results.
abstract interface class PairPlayer {
  /// Plays all [pairs], and gives the position and the result of each as soon
  /// as it is there. Fails if a match does.
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs);

  /// Stops what is still being played. Streams of [play] end with an error.
  void close();
}

/// Plays on the thread that asks, a few milliseconds at a time, so that an app
/// can draw and react in between.
class LocalPairPlayer implements PairPlayer {
  LocalPairPlayer(this._catalog);

  final CardCatalog _catalog;
  bool _isClosed = false;

  /// Since the last pause, also when that was in another [play]. Otherwise many
  /// short ones in a row would never pause.
  final Stopwatch _work = Stopwatch()..start();
  int _slice = 12;

  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) async* {
    for (final (i, pair) in pairs.indexed) {
      for (final record in pair.steps(_catalog)) {
        if (_work.elapsedMilliseconds >= _slice) {
          final pause = Stopwatch()..start();
          await Future<void>.delayed(Duration.zero);
          // Browsers wake a tab in the background about once a second. Longer
          // slices keep the run going there, where nobody waits for a frame.
          _slice = pause.elapsedMilliseconds > 300 ? 800 : 12;
          _work.reset();
        }
        if (_isClosed) {
          throw const PairPlayerClosed();
        }
        if (record != null) {
          yield (i, record);
        }
      }
    }
  }

  @override
  void close() => _isClosed = true;
}

/// Something that plays one pair at a time beside the thread that asks, such as
/// a web worker.
abstract interface class PairWorker {
  /// Completes when this worker can play, and fails if it never will.
  Future<void> start();

  /// Throws [PairWorkerLost] if this worker can play no more, and anything else
  /// if the matches themselves fail.
  Future<MatchupRecord> play(MatchPair pair);

  /// Ends the worker, also while it starts or in the middle of a match.
  void close();
}

/// The [PairPlayer] was closed before all matches were played.
class const PairPlayerClosed() implements Exception;

/// A [PairWorker] did not start, or broke. Others can play its matches.
class const PairWorkerLost(final String reason) implements Exception {
  @override
  String toString() => 'PairWorkerLost: $reason';
}

/// Plays on several [PairWorker]s at the same time, and on this thread if none
/// of them works.
class PooledPairPlayer implements PairPlayer {
  /// Starts all [workers]. Each one plays as soon as it is ready.
  PooledPairPlayer(this._catalog, Iterable<PairWorker> workers)
    : _workers = workers.toSet() {
    for (final worker in _workers.toList()) {
      unawaited(_employ(worker));
    }
  }

  final CardCatalog _catalog;
  final Queue<_Task> _waiting = Queue();
  final Set<_Batch> _batches = {};

  /// Those that play, or may still start to.
  final Set<PairWorker> _workers;
  final Set<PairWorker> _idle = {};

  /// One for good, so that it knows when it last let others work.
  late final LocalPairPlayer _local = LocalPairPlayer(_catalog);
  bool _isPlayingHere = false;
  bool _isClosed = false;

  Future<void> _employ(PairWorker worker) async {
    try {
      await worker.start();
      _idle.add(worker);
    } on Object {
      // Why does not matter: the others play its share.
      _dismiss(worker);
    }
    _next();
  }

  void _dismiss(PairWorker worker) {
    _workers.remove(worker);
    worker.close();
  }

  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) {
    late final _Batch batch;
    batch = _Batch(
      pairs.length,
      onListen: () {
        if (_isClosed) {
          batch.fail(const PairPlayerClosed());
        } else {
          _batches.add(batch);
          _waiting.addAll([
            for (final (i, pair) in pairs.indexed) _Task(batch, i, pair),
          ]);
          _next();
        }
      },
      onEnd: () {
        _batches.remove(batch);
        _waiting.removeWhere((task) => task.batch == batch);
      },
    );
    return batch.results;
  }

  void _next() {
    while (!_isClosed && _waiting.isNotEmpty && _idle.isNotEmpty) {
      final worker = _idle.first;
      _idle.remove(worker);
      unawaited(_give(worker, _waiting.removeFirst()));
    }
    if (!_isClosed &&
        _workers.isEmpty &&
        _waiting.isNotEmpty &&
        !_isPlayingHere) {
      unawaited(_playHere());
    }
  }

  Future<void> _give(PairWorker worker, _Task task) async {
    try {
      final record = await worker.play(task.pair);
      _idle.add(worker);
      task.batch.add(task.index, record);
    } on PairWorkerLost {
      _dismiss(worker);
      if (!task.batch.hasEnded) {
        _waiting.addFirst(task);
      }
    } on Object catch (error, stackTrace) {
      _idle.add(worker);
      task.batch.fail(error, stackTrace);
    }
    _next();
  }

  /// Plays everything that waits on this thread, because no worker is left.
  Future<void> _playHere() async {
    _isPlayingHere = true;
    while (!_isClosed && _waiting.isNotEmpty) {
      final task = _waiting.removeFirst();
      try {
        await for (final (_, record) in _local.play([task.pair])) {
          task.batch.add(task.index, record);
        }
      } on Object catch (error, stackTrace) {
        task.batch.fail(error, stackTrace);
      }
    }
    _isPlayingHere = false;
  }

  @override
  void close() {
    if (_isClosed) {
      return;
    }
    _isClosed = true;
    _local.close();
    for (final worker in _workers) {
      worker.close();
    }
    for (final batch in _batches.toList()) {
      batch.fail(const PairPlayerClosed());
    }
  }
}

class const _Task(
  final _Batch batch,

  /// Position of [pair] in the [batch].
  final int index,
  final MatchPair pair,
);

/// The pairs of one [PairPlayer.play], and where their results go.
class _Batch {
  _Batch(
    this._left, {
    required void Function() onListen,
    required this._onEnd,
  }) {
    _controller
      ..onListen = () {
        onListen();
        _endIfDone();
      }
      ..onCancel = _end;
  }

  final StreamController<(int, MatchupRecord)> _controller = StreamController();
  final void Function() _onEnd;

  /// Pairs that have no result yet.
  int _left;
  bool hasEnded = false;

  Stream<(int, MatchupRecord)> get results => _controller.stream;

  void add(int index, MatchupRecord record) {
    if (!hasEnded) {
      _controller.add((index, record));
      _left--;
      _endIfDone();
    }
  }

  void fail(Object error, [StackTrace? stackTrace]) {
    if (!hasEnded) {
      _controller.addError(error, stackTrace);
      _end();
    }
  }

  void _endIfDone() {
    if (_left == 0) {
      _end();
    }
  }

  void _end() {
    if (!hasEnded) {
      hasEnded = true;
      unawaited(_controller.close());
      _onEnd();
    }
  }
}
