import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Lets things follow a finger evenly in the browsers of an iPhone.
///
/// There, the moves of a finger do not come in step with the frames: one frame
/// gets two of them and the next one gets none, so a page that is dragged
/// stands still and then jumps, however fast it draws. Here each frame shows
/// where the finger was a fixed moment ago instead.
///
/// Call [ensureInitialized] first in `main`, in place of that of
/// [WidgetsFlutterBinding].
class SmoothTouchBinding extends WidgetsFlutterBinding {
  /// Makes this binding on an iPhone in a browser. Everywhere else it is the
  /// usual one, or the one that a test has made. [isNeeded] is for tests.
  static void ensureInitialized({bool? isNeeded}) {
    if (isNeeded ?? (kIsWeb && defaultTargetPlatform == .iOS)) {
      _made ??= SmoothTouchBinding();
    } else {
      WidgetsFlutterBinding.ensureInitialized();
    }
  }

  static SmoothTouchBinding? _made;

  late final _moves = SmoothMoves(super.handlePointerEvent);
  bool _isWaiting = false;

  @override
  void handlePointerEvent(PointerEvent event) {
    if (event.kind != .touch) return super.handlePointerEvent(event);
    _moves.add(event);
    _waitForFrame();
  }

  void _waitForFrame() {
    if (_isWaiting || !_moves.isWaiting) return;
    _isWaiting = true;
    // Before the frame is built, so that it already shows the move.
    scheduleFrameCallback((_) {
      _isWaiting = false;
      _moves.showAt(currentSystemFrameTimeStamp);
      _waitForFrame();
    });
  }
}

/// Takes the touches as they come and gives them to [send], with one move in
/// each frame. All that is no move goes on at once, because a browser allows
/// some things only while it tells of a tap.
class SmoothMoves {
  /// Creates it.
  SmoothMoves(this.send);

  /// Gets the touches.
  final void Function(PointerEvent event) send;

  /// The longest time that a finger may be ahead of what follows it. A little
  /// more than two frames, or else it feels slow.
  static const longestLag = Duration(milliseconds: 34);

  final _fingers = <int, _Finger>{};
  Duration _lag = Duration.zero;
  Duration _frame = Duration.zero;

  /// Whether the next frame counts: a finger moves, or one did just now. A frame
  /// that gets no move tells how late they are.
  bool get isWaiting => _fingers.values.any(
    (it) => it.waiting.isNotEmpty || (_frame - it.newest).abs() < longestLag,
  );

  /// Takes the next [event] of a finger.
  void add(PointerEvent event) {
    final finger = _fingers[event.pointer];
    if (event is PointerMoveEvent && finger != null) {
      _learnLag(finger.newest, event.timeStamp);
      finger
        ..newest = event.timeStamp
        ..waiting.add(event);
      return;
    }
    // All fingers, or else two of them change places in time.
    for (final finger in _fingers.values.toList()) {
      if (finger.waiting.isEmpty) continue;
      final last = finger.waiting.last;
      finger.waiting.clear();
      _move(finger, last, last.position, last.timeStamp);
    }
    switch (event) {
      case PointerDownEvent():
        // One slow frame does not make all touches after it late.
        if (_fingers.isEmpty) _lag = _lag * 3 ~/ 4;
        _fingers[event.pointer] = _Finger(event.position, event.timeStamp);
      case PointerUpEvent() || PointerCancelEvent():
        _fingers.remove(event.pointer);
      case _:
    }
    send(event);
  }

  /// A frame can only show a place between two moves if the later one is there
  /// already. So the lag is as long as the last frame would have needed.
  void _learnLag(Duration before, Duration now) {
    // The finger had stopped, or this is the first move.
    if (now - before > const Duration(milliseconds: 25)) return;
    final needed = _frame - before;
    if (needed > _lag) _lag = needed > longestLag ? longestLag : needed;
  }

  /// Moves all fingers to where they were a moment before [frame].
  void showAt(Duration frame) {
    _frame = frame;
    final time = frame - _lag;
    for (final finger in _fingers.values.toList()) {
      final waiting = finger.waiting;
      if (waiting.isEmpty) continue;
      // Clocks that have nothing to do with each other.
      if ((frame - waiting.last.timeStamp).abs() > const Duration(seconds: 1)) {
        final last = waiting.last;
        waiting.clear();
        _move(finger, last, last.position, last.timeStamp);
        continue;
      }
      PointerMoveEvent? reached;
      while (waiting.isNotEmpty && waiting.first.timeStamp <= time) {
        reached = waiting.removeAt(0);
      }
      if (reached != null) {
        final PointerMoveEvent(:position, :timeStamp) = reached;
        if (waiting.isEmpty || timeStamp == time) {
          _move(finger, reached, position, timeStamp);
          continue;
        }
      }
      final next = waiting.first;
      final from = reached?.position ?? finger.position;
      final start = reached?.timeStamp ?? finger.time;
      final way = (next.timeStamp - start).inMicroseconds;
      final gone = (time - start).inMicroseconds;
      // The finger was not that far yet.
      if (gone <= 0 || way <= 0) continue;
      _move(finger, next, Offset.lerp(from, next.position, gone / way)!, time);
    }
  }

  void _move(
    _Finger finger,
    PointerMoveEvent event,
    Offset position,
    Duration time,
  ) {
    final delta = position - finger.position;
    finger
      ..position = position
      ..time = time;
    send(event.copyWith(position: position, delta: delta, timeStamp: time));
  }
}

class _Finger {
  _Finger(this.position, this.time) : newest = time;

  /// What was sent last, and when the finger was there.
  Offset position;
  Duration time;

  /// When the newest move was.
  Duration newest;

  final List<PointerMoveEvent> waiting = [];
}
