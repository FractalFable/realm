import 'dart:async';
import 'dart:convert';

import 'package:realm_web_worker/background.dart';
import 'package:test/test.dart';

/// Counts from 1 to `to`, and says with what it started.
void Function(Map<String, Object?> question) _count(
  String start,
  Answer answer,
) {
  if (start == 'broken') throw StateError('no good start');
  return (question) {
    final to = question['to'];
    if (to is! int) throw ArgumentError.value(to, 'to');
    for (var i = 1; i <= to; i++) {
      answer({'start': start, 'at': i});
    }
  };
}

void main() {
  BackgroundThread open(Iterable<String> start, {Duration? patience}) {
    final thread = openBackground(
      _count,
      script: 'unused.js',
      start: start,
      patience: patience,
    );
    addTearDown(thread.close);
    return thread;
  }

  Matcher isLost([String? reason]) => isA<BackgroundLost>().having(
    (lost) => lost.reason,
    'reason',
    contains(reason ?? ''),
  );

  group('in an isolate', () {
    test('starts with all pieces, and answers in the order of the '
        'questions', () async {
      final thread = open(['a', '', 'b', 'c']);
      // Asked before the program is there.
      final first = thread.ask({'to': 3}).toList();
      final second = thread.ask({'to': 0}).toList();
      await thread.ready;
      final third = thread.ask({'to': 1}).single;
      expect(await first, [
        for (var i = 1; i <= 3; i++) {'start': 'abc', 'at': i},
      ]);
      expect(await second, isEmpty);
      expect(await third, {'start': 'abc', 'at': 1});
    });

    test('one question that goes wrong does not stop the others', () async {
      final thread = open(['a']);
      final wrong = thread.ask({'to': 'x'}).toList();
      final right = thread.ask({'to': 1}).toList();
      await expectLater(wrong, throwsStateError);
      expect(await right, hasLength(1));
    });

    test('is lost when it cannot start', () async {
      final thread = open(['broken']);
      final asked = thread.ask({'to': 1}).toList();
      unawaited(expectLater(thread.ready, throwsA(isLost('no good start'))));
      await expectLater(asked, throwsA(isLost('no good start')));
      await expectLater(thread.ask({'to': 1}), emitsError(isLost()));
    });

    test('closes in the middle', () async {
      final thread = open(['a']);
      await thread.ready;
      final asked = thread.ask({'to': 1 << 50}).toList();
      thread.close();
      await expectLater(asked, throwsA(isLost('closed')));
    });
  });

  group('on any device', () {
    late List<String> sent;
    late void Function(Map<String, Object?> json) say;
    late void Function(String reason) lose;
    late List<String> reasons;
    late int closed;

    BackgroundThread fake({
      Duration? patience,
      Duration? startWithin,
      Iterable<String> start = const ['a'],
      bool Function()? mayPause,
    }) {
      (sent, reasons, closed) = ([], [], 0);
      return BackgroundThread(
        ({required onText, required onLost}) {
          say = (json) => onText(jsonEncode(json));
          lose = onLost;
          return (send: sent.add, close: () => closed++);
        },
        start: start,
        patience: patience,
        startWithin: startWithin,
        onLost: reasons.add,
        mayPause: mayPause ?? () => true,
      );
    }

    Future<void> started() => Future<void>.delayed(Duration.zero);

    test('pauses between the pieces, but not on a hidden page', () async {
      Iterable<String> slow() sync* {
        for (final piece in ['a', 'b', 'c']) {
          final time = Stopwatch()..start();
          while (time.elapsedMilliseconds < 9) {}
          yield piece;
        }
      }

      fake(start: slow());
      await started();
      expect(sent, ['a']);
      await started();
      expect(sent, ['a', 'b']);
      fake(start: slow(), mayPause: () => false);
      await started();
      expect(sent, ['a', 'b', 'c', '']);
    });

    test('tells everybody once when it is lost', () async {
      final thread = fake();
      final asked = [
        for (var i = 0; i < 2; i++) thread.ask({'to': i}).toList(),
      ];
      final lost = [
        for (final each in asked) expectLater(each, throwsA(isLost('gone'))),
      ];
      lose('gone');
      lose('again');
      await Future.wait(lost);
      // What still comes does no harm.
      say({'answer': <String, Object?>{}});
      thread.close();
      expect(reasons, ['gone']);
      expect(closed, 1);
      await started();
      expect(sent, isEmpty);
    });

    test('is lost when it stays silent, but not while it answers', () async {
      const patience = Duration(milliseconds: 200);
      final silent = fake(patience: patience);
      await expectLater(silent.ready, throwsA(isLost('did not start')));

      final thread = fake(patience: patience);
      await started();
      say({'ready': true});
      // Nothing is asked, so it may be silent.
      await Future<void>.delayed(patience * 2);
      final answers = thread.ask({'to': 5}).toList();
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(patience ~/ 3);
        say({
          'answer': {'at': i},
        });
      }
      say({'done': true});
      expect(await answers, hasLength(5));
      expect(reasons, isEmpty);

      final unanswered = thread.ask({'to': 1}).toList();
      await expectLater(unanswered, throwsA(isLost('did not answer')));
    });

    test('may have a time to start, and all the time to answer', () async {
      const time = Duration(milliseconds: 150);
      final silent = fake(startWithin: time);
      await expectLater(silent.ready, throwsA(isLost('did not start')));
      expect(reasons, hasLength(1));

      final slow = fake(startWithin: time);
      await started();
      say({'ready': true});
      final answers = slow.ask({'to': 1}).toList();
      await Future<void>.delayed(time * 2);
      say({'done': true});
      expect(await answers, isEmpty);
      expect(reasons, isEmpty);
    });

    test('closes after the last question, or at once when nobody listens to it '
        'any more', () async {
      final done = fake();
      final other = done.ask({'to': 0}).toList();
      final last = done.ask({'to': 0}, isLast: true).toList();
      await started();
      say({'ready': true});
      say({'done': true});
      expect(await other, isEmpty);
      expect(closed, 0);
      say({'done': true});
      expect(await last, isEmpty);
      expect(closed, 1);

      final left = fake(patience: const Duration(seconds: 30));
      final listening = left.ask({'to': 1}, isLast: true).listen((_) {});
      // Not only later, because a test with a fake clock looks for timers then.
      unawaited(listening.cancel());
      expect(closed, 1);
      expect(reasons, isEmpty);
    });

    test('is not lost, but closed, without a word', () {
      fake().close();
      expect(reasons, isEmpty);
      expect(closed, 1);
    });

    test('is lost when it cannot even be opened', () async {
      final thread = BackgroundThread(
        ({required onText, required onLost}) => throw UnsupportedError('no'),
        start: const ['a'],
      );
      await expectLater(thread.ready, throwsA(isLost('no')));
      await expectLater(thread.ask({'to': 1}), emitsError(isLost('no')));
    });
  });
}
