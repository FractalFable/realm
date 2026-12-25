import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';

import '../sample.dart';

void main() {
  final first = sample('First');
  late FakeSongRequestRepository repository;
  late SongRequestsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeSongRequestRepository([first]);
    cubit = SongRequestsCubit(repository, onRefused: () => refusals++);
    addTearDown(() => unawaited(cubit.close()));
    addTearDown(repository.close);
  });

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        SongRequestsFailure(offline),
        const SongRequestsLoading(),
        SongRequestsReady([first]),
      ]),
    );
    await cubit.refresh();
    await cubit.retry();
    await states;
    expect(cubit.state.waiting, 1);
  });

  test('keeps what it knows when the server is gone', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    await cubit.refresh();
    expect(cubit.state, SongRequestsReady([first], isOutdated: true));
    await cubit.refresh();
    expect(cubit.state, SongRequestsReady([first]));
  });

  test('hears about a new song', () async {
    cubit.start();
    await pumpEventQueue();
    repository.arrive(sample('Second'));
    await pumpEventQueue();
    expect(cubit.state.waiting, 2);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('decides once, even if somebody taps twice', () async {
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final deciding = cubit.setStatus(first.id, .played);
    expect(cubit.state, SongRequestsReady([first], sending: {first.id}));
    expect(await cubit.setStatus(first.id, .declined), isNull);
    slow.complete();
    expect(await deciding, isNull);
    expect(cubit.state, SongRequestsReady([sample('First', status: .played)]));
    expect(cubit.state.waiting, 0);
  });

  test(
    'a change during a decision does not bring the old status back',
    () async {
      cubit.start();
      await pumpEventQueue();
      final states = <SongRequestsState>[];
      final watching = cubit.stream.listen(states.add);
      final deciding = cubit.setStatus(first.id, .played);
      repository.arrive(sample('Second'));
      await deciding;
      await pumpEventQueue();
      await watching.cancel();
      // As soon as staff can tap again, they see what they decided.
      final free = states.whereType<SongRequestsReady>().firstWhere(
        (state) => state.sending.isEmpty,
      );
      expect(free.requests.first.status, SongRequestStatus.played);
      expect(cubit.state.waiting, 1);
    },
  );

  test('asks again after an answer that can be too old', () async {
    cubit.start();
    await pumpEventQueue();
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..announce(tablesChangedEvent);
    await pumpEventQueue();
    expect(repository.fetches, 2);
    repository
      ..arrive(sample('Second'))
      ..arrive(sample('Third'));
    await pumpEventQueue();
    slow.complete();
    await pumpEventQueue();
    expect(repository.fetches, 3);
    expect(cubit.state.waiting, 3);
  });

  test('says why a decision failed, and can decide again', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    expect(await cubit.setStatus(first.id, .played), offline);
    expect(cubit.state, SongRequestsReady([first]));
    expect(await cubit.setStatus(first.id, .declined), isNull);
    expect(repository.requests.single.status, SongRequestStatus.declined);
  });

  test('reports when the session has ended, also after closing', () async {
    final refusal = ApiError(code: .unauthorized, message: 'No.');
    repository.errors.addAll([refusal, refusal]);
    await cubit.refresh();
    expect(refusals, 1);
    repository.errors.add(refusal);
    await cubit.setStatus(first.id, .played);
    expect(refusals, 2); // Only once for each.
    final last = cubit.setStatus(first.id, .played);
    await cubit.close();
    await last;
    expect(refusals, 3);
  });

  testWidgets('asks now and then without a connection', (tester) async {
    cubit.start();
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected()); // Stops the timer.
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
  });
}
