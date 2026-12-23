import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:test/test.dart';

void main() {
  late HashQueue queue;
  late List<String> started;
  late Map<String, Completer<void>> tasks;
  late Map<String, Object> failed;
  setUp(() {
    queue = HashQueue(concurrency: 1);
    started = [];
    tasks = {};
    failed = {};
  });

  /// Queues a task that runs until [finish].
  void add(String name, {String? client}) {
    tasks[name] = Completer();
    unawaited(
      queue
          .run(() {
            started.add(name);
            return tasks[name]!.future;
          }, client: client)
          .then<void>((_) {}, onError: (Object e) => failed[name] = e),
    );
  }

  void finish(FakeAsync async, String name) {
    tasks[name]!.complete();
    async.flushMicrotasks();
  }

  test('runs a few at once, and known people first', () {
    fakeAsync((async) {
      queue = HashQueue(concurrency: 2);
      add('a', client: '1');
      add('b', client: '2');
      add('c', client: '3');
      add('d', client: '4');
      add('known');
      async.flushMicrotasks();
      expect(started, ['a', 'b']);
      finish(async, 'b');
      expect(started, ['a', 'b', 'known']);
      finish(async, 'a');
      finish(async, 'known');
      expect(started, ['a', 'b', 'known', 'c', 'd']);
      finish(async, 'c');
      finish(async, 'd');
      add('e', client: '5');
      add('f', client: '6');
      async.flushMicrotasks();
      expect(started.skip(5), ['e', 'f']);
    });
  });

  test('keeps places for known people when it is full', () {
    fakeAsync((async) {
      for (var i = 0; i < 14; i++) {
        add('guest $i', client: '$i');
      }
      async.flushMicrotasks();
      // One runs and 12 wait.
      expect(failed.keys, ['guest 13']);
      for (var i = 0; i < 5; i++) {
        add('known $i');
      }
      async.flushMicrotasks();
      expect(failed.keys, ['guest 13', 'known 4']);
      expect(failed.values, everyElement(isA<ServerBusyException>()));
    });
  });

  test('one address cannot fill the queue', () {
    fakeAsync((async) {
      for (var i = 0; i < 5; i++) {
        add('$i', client: 'same');
      }
      add('other', client: 'other');
      async.flushMicrotasks();
      expect(failed.keys, ['4']);
      finish(async, '0');
      add('again', client: 'same');
      async.flushMicrotasks();
      expect(failed.keys, ['4']);
    });
  });

  test('gives up after 10 seconds without running the task', () {
    fakeAsync((async) {
      add('slow', client: '1');
      add('late', client: '2');
      async.elapse(const Duration(seconds: 9));
      expect(failed, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(failed.keys, ['late']);
      add('next', client: '2');
      finish(async, 'slow');
      expect(started, ['slow', 'next']);
      async.elapse(const Duration(seconds: 20));
      expect(failed.keys, ['late']);
    });
  });

  test('a task that fails gives its turn back', () async {
    await expectLater(
      queue.run<void>(() => throw StateError('broken'), client: '1'),
      throwsStateError,
    );
    expect(await queue.run(() async => 7), 7);
  });
}
