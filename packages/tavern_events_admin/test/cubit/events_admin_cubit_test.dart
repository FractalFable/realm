import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_events.dart';

void main() {
  late FakeEventAdminRepository repository;
  late EventsAdminCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = EventsAdminCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  EventsDto all() => (cubit.state as EventsAdminReady).all;
  List<String> ids() => [for (final event in all().events) event.id];

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const EventsAdminLoading(),
        EventsAdminFailure(offline),
        const EventsAdminLoading(),
        EventsAdminReady(
          EventsDto(events: repository.events, galleries: repository.galleries),
        ),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('a failed refresh keeps the events', () async {
    await cubit.load();
    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(ids(), hasLength(3));
  });

  test('only the last of two fetches counts', () async {
    final slow = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = slow.future;
    final first = cubit.refresh();
    repository.delay = null;
    await cubit.refresh();
    slow.complete();
    expect(await first, isNull);
    expect(ids(), hasLength(3));
  });

  test('has the change, also when the server refused it', () async {
    await cubit.load();
    await cubit.change((events) => events.deleteEvent('old'));
    expect(ids(), ['quiz', 'band']);
    repository
      ..events = []
      ..errors.add(offline);
    final result = await cubit.change((events) => events.deleteEvent('quiz'));
    expect(result.errorOrNull, offline);
    expect(ids(), isEmpty);
  });

  test('forgets the events if they are unknown after a change', () async {
    await cubit.load();
    repository.errors.addAll([null, offline]);
    await cubit.change((events) => events.deleteEvent('old'));
    expect(cubit.state, EventsAdminFailure(offline));
  });

  test('says so when the server refuses the person, also late', () async {
    await cubit.load();
    repository.errors.add(forbidden);
    await cubit.refresh();
    expect(refusals, 1);
    final late = Completer<void>();
    repository
      ..errors.add(forbidden)
      ..delay = late.future;
    final change = cubit.change((events) => events.deleteEvent('old'));
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 2);
    await cubit.load(); // Does nothing any more.
  });
}
