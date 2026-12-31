import 'dart:async';
import 'dart:collection';
import 'dart:convert';

/// Gives the app something that can be written as JSON.
typedef Answer = void Function(Map<String, Object?> json);

/// What runs beside the app. It gets the text that the app starts it with, and
/// returns what takes one question after the other. Each can have any number of
/// answers, all of them given before that returns.
typedef BackgroundProgram =
    void Function(Map<String, Object?> question) Function(
      String start,
      Answer answer,
    );

/// The other thread did not start, broke, stays silent, or was closed. What it
/// was asked can be done elsewhere.
class const BackgroundLost(final String reason) implements Exception {
  @override
  String toString() => 'BackgroundLost: $reason';
}

/// How texts get to the other thread.
typedef Wire = ({void Function(String text) send, void Function() close});

/// Starts the other thread. Its texts go to `onText`, and why there will be none
/// any more goes to `onLost`.
typedef OpenWire = Wire Function({
  required void Function(String text) onText,
  required void Function(String reason) onLost,
});

/// The side of the app. All texts are JSON, but for the first ones: together
/// they are what the program starts with, and an empty one ends them.
class BackgroundThread {
  /// Sends the pieces of [start], with pauses in which the app can draw. All at
  /// once could stop it for up to a second on a phone.
  ///
  /// The thread is lost when it says nothing for as long as `patience`, though it
  /// should, or when it does not start within `startWithin`. Why it is lost also
  /// goes to `onLost`, unless it was [close]d.
  BackgroundThread(
    OpenWire open, {
    required Iterable<String> start,
    this._patience,
    Duration? startWithin,
    this._onLost,
    bool Function() mayPause = _always,
  }) : _startWithin = startWithin ?? _patience {
    _ready.future.ignore(); // Not everybody waits for it.
    try {
      _wire = open(onText: _onText, onLost: _lose);
    } on Object catch (error) {
      _lose('$error');
      return;
    }
    final pieces = start.iterator;
    void send() {
      try {
        final time = Stopwatch()..start();
        while (pieces.moveNext()) {
          if (pieces.current.isNotEmpty) _wire!.send(pieces.current);
          if (time.elapsedMilliseconds >= 8 && mayPause()) {
            _next = Timer(Duration.zero, send);
            return;
          }
        }
        _wire!.send('');
        _early!.forEach(_wire!.send);
        _early = null;
        _waitForIt();
      } on Object catch (error) {
        _lose('$error');
      }
    }

    _next = Timer(Duration.zero, send);
  }

  final Duration? _patience;
  final Duration? _startWithin;
  final void Function(String reason)? _onLost;
  final _ready = Completer<void>();

  /// Where the answers to each question go that is not done.
  final _open = Queue<StreamController<Map<String, Object?>>>();
  Wire? _wire;
  Timer? _next;
  Timer? _silence;

  /// Questions from before the program had all to start with.
  List<String>? _early = [];
  BackgroundLost? _lost;

  static bool _always() => true;

  /// Completes when the program has started, or fails with [BackgroundLost].
  Future<void> get ready => _ready.future;

  /// Asks something that can be written as JSON. The stream has all answers and
  /// ends after the last one. It fails with a [StateError] if this one went
  /// wrong, and with [BackgroundLost] if there will be no answers any more.
  ///
  /// If it [isLast], the thread is [close]d as soon as it is done or nobody
  /// listens to it any more.
  Stream<Map<String, Object?>> ask(Object question, {bool isLast = false}) {
    final answers = StreamController<Map<String, Object?>>(
      onCancel: isLast ? close : null,
    );
    if (_lost case final lost?) {
      _end(answers, lost);
      return answers.stream;
    }
    _open.add(answers);
    final text = jsonEncode(question);
    if (_early case final early?) {
      early.add(text);
    } else {
      _wire!.send(text);
      // More questions do not make it wait longer for the first answer.
      if (_silence == null) _waitForIt();
    }
    return answers.stream;
  }

  void _onText(String text) {
    if (_lost != null) return;
    switch ((jsonDecode(text) as Map).cast<String, Object?>()) {
      case {'answer': final Map<Object?, Object?> answer}:
        _open.first.add(answer.cast());
      case {'error': final String error}:
        _end(_open.removeFirst(), StateError(error));
      case {'lost': final String reason}:
        _lose(reason);
      case {'ready': _}:
        _ready.complete();
      default:
        _end(_open.removeFirst());
    }
    _waitForIt();
  }

  void _waitForIt() {
    _silence?.cancel();
    final hasStarted = _ready.isCompleted;
    final isWaiting = !hasStarted || _open.isNotEmpty;
    _silence = switch (hasStarted ? _patience : _startWithin) {
      final time? when isWaiting && _lost == null => Timer(
        time,
        () => _lose('It did not ${hasStarted ? 'answer' : 'start'}.'),
      ),
      _ => null,
    };
  }

  void _lose(String reason) {
    if (_lost != null) return;
    _onLost?.call(reason);
    _stop(BackgroundLost(reason));
  }

  void _stop(BackgroundLost lost) {
    _lost = lost;
    _next?.cancel();
    _silence?.cancel();
    _wire?.close();
    if (!_ready.isCompleted) _ready.completeError(lost);
    while (_open.isNotEmpty) {
      _end(_open.removeFirst(), lost);
    }
  }

  static void _end(
    StreamController<Map<String, Object?>> answers, [
    Object? error,
  ]) {
    if (error != null) answers.addError(error);
    unawaited(answers.close());
  }

  /// Ends the program at once, also in the middle of a question.
  void close() {
    if (_lost == null) _stop(const BackgroundLost('It was closed.'));
  }
}

/// The other side: runs a [BackgroundProgram] with the texts that it gets.
class ProgramHost(
  final BackgroundProgram _program,
  final void Function(String text) _send,
) {
  final _start = StringBuffer();
  void Function(Map<String, Object?> question)? _take;

  void receive(String text) {
    final take = _take;
    try {
      if (take != null) {
        take((jsonDecode(text) as Map).cast());
        _reply(const {'done': true});
      } else if (text.isNotEmpty) {
        _start.write(text);
      } else {
        final start = '$_start';
        _start.clear();
        _take = _program(start, (json) => _reply({'answer': json}));
        _reply(const {'ready': true});
      }
    } on Object catch (error, trace) {
      _reply({take == null ? 'lost' : 'error': '$error\n$trace'});
    }
  }

  void _reply(Map<String, Object?> json) => _send(jsonEncode(json));
}
