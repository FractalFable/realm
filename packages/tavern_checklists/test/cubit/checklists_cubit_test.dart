import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  final opening = sample('Opening');
  late FakeChecklistRepository repository;
  late ChecklistsCubit cubit;
  late DateTime now;
  late int refusals;
  setUp(() {
    now = DateTime(2026, 6, 17, 16, 10, 40);
    refusals = 0;
    repository = FakeChecklistRepository(checklists: [opening]);
    cubit = ChecklistsCubit(
      repository,
      onRefused: () => refusals++,
      lookEvery: const Duration(milliseconds: 5),
      clock: () => now,
    );
    addTearDown(() => unawaited(cubit.close()));
    addTearDown(repository.close);
  });
  ChecklistsReady ready() => cubit.state as ChecklistsReady;
  CurrentRound round() => ready().current.single;

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        ChecklistsFailure(offline),
        const ChecklistsLoading(),
        ChecklistsReady(
          ChecklistsDto(checklists: [opening], ticks: const []),
          now: DateTime.utc(2026, 6, 17, 16, 10),
        ),
      ]),
    );
    expect(await cubit.refresh(), offline);
    await cubit.retry();
    await states;
    expect(cubit.state.waiting, 1);
  });

  test('keeps what it knows when the server is gone', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(ready().isOutdated, isTrue);
    expect(cubit.state.waiting, 1);
    await cubit.refresh();
    expect(ready().isOutdated, isFalse);
  });

  test('ticks off and takes back, and shows that at once', () async {
    await cubit.refresh();
    final answer = Completer<void>();
    repository.delay = answer.future;
    final ticking = cubit.tick(round(), 'Lights', isDone: true);
    expect(ready().sending, {round().keyOf('Lights'): true});
    // A second tap does nothing.
    expect(await cubit.tick(round(), 'Lights', isDone: false), isNull);
    answer.complete();
    expect(await ticking, isNull);
    expect(ready().sending, isEmpty);
    expect(round().ticks.keys, ['Lights']);
    await cubit.tick(round(), 'Till', isDone: true);
    expect(round().isDone, isTrue);
    expect(cubit.state.waiting, 0);
    await cubit.tick(round(), 'Till', isDone: false);
    expect(round().doneTasks, 1);
  });

  test('a tick that fails goes away again', () async {
    await cubit.refresh();
    final gone = ApiError(code: .conflict, message: 'Changed.');
    repository.errors.add(gone);
    final fetches = repository.fetches;
    expect(await cubit.tick(round(), 'Lights', isDone: true), gone);
    expect(repository.fetches, fetches + 1);
    expect(ready().sending, isEmpty);
    expect(round().doneTasks, 0);
  });

  test('a tick stays when the server is gone right after it', () async {
    await cubit.refresh();
    for (final isDone in [true, false]) {
      final answer = Completer<void>();
      repository.delay = answer.future;
      final ticking = cubit.tick(round(), 'Lights', isDone: isDone);
      repository.errors.add(offline); // For the fetch that follows.
      answer.complete();
      expect(await ticking, isNull);
      expect(ready().isOutdated, isTrue);
      expect(ready().sending, isEmpty);
      expect(round().doneTasks, isDone ? 1 : 0);
    }
  });

  test('a list comes and gets late by itself', () async {
    now = DateTime(2026, 6, 17, 15, 59);
    repository.checklists[0] = sample('Opening', days: {.wednesday});
    cubit.start();
    await pumpEventQueue();
    expect(ready().current, isEmpty);
    now = DateTime(2026, 6, 17, 16);
    await cubit.stream.firstWhere((state) => state.waiting == 1);
    expect(round().isLate, isFalse);
    now = DateTime(2026, 6, 17, 17);
    await cubit.stream.first;
    expect(round().isLate, isTrue);
    expect(repository.fetches, 1);
  });

  test('follows what others do, until it closes', () async {
    cubit.start();
    await pumpEventQueue();
    repository
      ..ticks.add(done(opening, 'Lights'))
      ..announce();
    await pumpEventQueue();
    expect(round().ticks['Lights']!.doneBy, 'Ana');
    final fetches = repository.fetches;
    repository.say(
      LiveReceived(
        LiveEvent(type: 'other', eventId: 'other', occurredAt: DateTime.now()),
      ),
    );
    await pumpEventQueue();
    expect(repository.fetches, fetches);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('asks again and again while there is no connection', () async {
    final offLine = ChecklistsCubit(
      repository,
      onRefused: () {},
      pollEvery: const Duration(milliseconds: 5),
    )..start();
    addTearDown(() => unawaited(offLine.close()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(repository.fetches, greaterThan(2));
    repository.say(const LiveConnected());
    await pumpEventQueue();
    final fetches = repository.fetches;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(repository.fetches, fetches);
  });

  test('an admin adds, changes, and removes a list', () async {
    await cubit.refresh();
    SaveChecklistRequest request(String? id, String name) =>
        SaveChecklistRequest(
          id: id,
          name: name,
          tasks: const ['Doors'],
          schedule: opening.schedule,
        );
    expect((await cubit.save(request(null, 'Closing'))).isOk, isTrue);
    expect(ready().all.checklists, hasLength(2));
    await cubit.save(request(opening.id, 'Start'));
    expect(ready().all.checklists.first.name, 'Start');
    await cubit.delete(opening.id);
    expect(ready().all.checklists.single.name, 'Closing');
  });

  test('says when the server refuses this person', () async {
    await cubit.refresh();
    final refused = ApiError(code: .unauthorized, message: 'No.');
    repository.errors.add(refused);
    await cubit.tick(round(), 'Lights', isDone: true);
    expect(refusals, 1);
    repository.errors.add(refused);
    await cubit.delete(opening.id);
    expect(refusals, 2);
    repository.errors.add(refused);
    await cubit.refresh();
    expect(refusals, 3);
  });
}
