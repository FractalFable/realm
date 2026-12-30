import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/src/smooth_touch.dart';

void main() {
  Duration ms(num value) => Duration(microseconds: (value * 1000).round());

  PointerMoveEvent moveTo(double y, num at, {int pointer = 1}) =>
      PointerMoveEvent(
        pointer: pointer,
        position: Offset(0, y),
        timeStamp: ms(at),
      );

  late List<PointerEvent> sent;
  late SmoothMoves moves;

  setUp(() {
    sent = [];
    moves = SmoothMoves(sent.add);
  });

  void down({int pointer = 1, num at = 0}) =>
      moves.add(PointerDownEvent(pointer: pointer, timeStamp: ms(at)));

  /// How far a finger at a steady speed moves a page in each frame. Every
  /// second move comes just after the frame that it was meant for.
  List<double> dragged({required double every}) {
    down();
    final steps = <double>[];
    const frame = 1000 / 60;
    var next = every;
    for (var i = 1; i < 60; i++) {
      final now = i * frame;
      final late = i.isOdd ? 14 : 6;
      while (next + late <= now) {
        moves.add(moveTo(next, next));
        next += every;
      }
      final before = sent.length;
      moves.showAt(ms(now));
      expect(sent.length - before, lessThan(2), reason: 'one move in a frame');
      steps.add(sent.skip(before).fold(0, (sum, it) => sum + it.delta.dy));
    }
    return steps;
  }

  for (final (name, every) in [('60', 1000 / 60), ('120', 1000 / 120)]) {
    test('a page follows a screen with $name touches in a second evenly', () {
      // The first frames find out how late the moves are.
      final steps = dragged(every: every).skip(6);

      expect(steps, everyElement(closeTo(1000 / 60, 0.1)));
    });
  }

  test('all other touches go on at once, after the moves before them', () {
    down();
    expect(sent.single, isA<PointerDownEvent>());

    moves
      ..add(moveTo(10, 8))
      ..add(moveTo(30, 16));
    expect(sent, hasLength(1));
    expect(moves.isWaiting, isTrue);

    moves.add(
      PointerUpEvent(
        pointer: 1,
        position: const Offset(0, 30),
        timeStamp: ms(20),
      ),
    );
    expect(sent, hasLength(3));
    expect(sent[1].position.dy, 30);
    expect(sent[1].delta.dy, 30);
    expect(sent[2], isA<PointerUpEvent>());
    expect(moves.isWaiting, isFalse);
  });

  test('a finger that stops is reached', () {
    down();
    for (var i = 1; i <= 5; i++) {
      moves
        ..add(moveTo(i * 10, i * 16))
        ..showAt(ms(i * 16 + 15));
    }
    expect(moves.isWaiting, isTrue);
    for (var i = 6; i <= 9; i++) {
      moves.showAt(ms(i * 16 + 15));
    }

    expect(moves.isWaiting, isFalse);
    expect(sent.last.position.dy, 50);
    expect(sent.fold<double>(0, (sum, it) => sum + it.delta.dy), 50);
  });

  test('two fingers do not mix', () {
    down();
    down(pointer: 2);
    moves
      ..add(moveTo(10, 8))
      ..add(moveTo(-20, 8, pointer: 2))
      ..showAt(ms(16));

    expect(
      {
        for (final event in sent.whereType<PointerMoveEvent>())
          event.pointer: event.delta.dy,
      },
      {1: 10, 2: -20},
    );
  });

  test('a second finger comes down after the moves of the first one', () {
    down();
    moves.add(moveTo(10, 8));
    down(pointer: 2, at: 10);

    expect(sent.map((it) => it.pointer), [1, 1, 2]);
    expect(sent[1].position.dy, 10);
  });

  test('moves still arrive if their clock is not that of the frames', () {
    down();
    moves
      ..add(moveTo(10, 8))
      ..showAt(const Duration(hours: 1));
    expect(sent.last.position.dy, 10);

    moves
      ..add(moveTo(20, 16))
      ..showAt(Duration.zero - const Duration(hours: 1));
    expect(sent.last.position.dy, 20);
  });

  test('a move of a finger that never came down goes on', () {
    moves.add(moveTo(10, 8));
    expect(sent, hasLength(1));
  });

  test('a finger that rests asks for no frames, whatever its clock', () {
    moves
      ..add(PointerDownEvent(pointer: 1, timeStamp: ms(5000)))
      ..add(moveTo(10, 5008))
      ..showAt(ms(100));

    expect(sent.last.position.dy, 10);
    expect(moves.isWaiting, isFalse);
  });

  test('the lag that one late frame asked for shrinks with each touch', () {
    /// How far the page is behind a finger after a few even moves.
    double behind(double start) {
      down(at: start);
      for (var i = 1; i <= 4; i++) {
        moves
          ..add(moveTo(i * 16, start + i * 16))
          ..showAt(ms(start + i * 16 + 1));
      }
      final last = sent.last.position.dy;
      moves.add(PointerUpEvent(pointer: 1, timeStamp: ms(start + 70)));
      return 64 - last;
    }

    down();
    // The frame at 60 comes 44 after the newest move, so the lag gets its
    // longest: 34. A quarter of it goes away with each touch.
    moves
      ..add(moveTo(16, 16))
      ..showAt(ms(60))
      ..add(moveTo(32, 32))
      ..showAt(ms(61))
      ..add(PointerUpEvent(pointer: 1, timeStamp: ms(70)));

    final first = behind(1000);
    for (var i = 2; i < 12; i++) {
      behind(i * 1000);
    }
    expect(first, greaterThan(16));
    expect(behind(20000), lessThan(4));
  });

  test('apps that are no page keep the binding that they have', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();

    SmoothTouchBinding.ensureInitialized();

    expect(WidgetsBinding.instance, same(binding));
  });
}
