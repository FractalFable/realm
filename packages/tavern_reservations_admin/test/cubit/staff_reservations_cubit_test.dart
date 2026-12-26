import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';

import '../sample.dart';

StaffReservationsReady _ready(
  List<ReservationDto> reservations, {
  bool isOutdated = false,
  Set<String> sending = const {},
}) => StaffReservationsReady(
  ReservationListDto(now: now, reservations: reservations, tables: tables),
  isOutdated: isOutdated,
  sending: sending,
);

void main() {
  final ana = sample('Ana');
  late FakeStaffReservationRepository repository;
  late StaffReservationsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeStaffReservationRepository(
      now: now,
      reservations: [ana],
      tables: tables,
    );
    cubit = StaffReservationsCubit(repository, onRefused: () => refusals++);
    addTearDown(() => unawaited(cubit.close()));
    addTearDown(repository.close);
  });

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        StaffReservationsFailure(offline),
        const StaffReservationsLoading(),
        _ready([ana]),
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
    expect(cubit.state, _ready([ana], isOutdated: true));
    await cubit.refresh();
    expect(cubit.state, _ready([ana]));
  });

  test('hears about a new wish', () async {
    cubit.start();
    await pumpEventQueue();
    repository.arrive(sample('Bor'));
    await pumpEventQueue();
    expect(cubit.state.waiting, 2);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('answers once, even if somebody taps twice', () async {
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final answering = cubit.answer(ana, .accepted, tableId: 't1');
    expect(cubit.state, _ready([ana], sending: {ana.id}));
    expect(await cubit.answer(ana, .declined, tableId: null), isNull);
    slow.complete();
    expect(await answering, isNull);
    expect(
      cubit.state,
      _ready([sample('Ana', status: .accepted, tableId: 't1')]),
    );
    expect(cubit.state.waiting, 0);
  });

  test('says why an answer failed, and can answer again', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    final bor = sample('Bor');
    repository.reservations.add(bor);
    expect(await cubit.answer(ana, .accepted, tableId: null), offline);
    expect(cubit.state, _ready([ana, bor])); // It has looked again.
    expect(await cubit.answer(ana, .declined, tableId: 't1'), isNull);
    expect(cubit.state, _ready([sample('Ana', status: .declined), bor]));
    final error = await cubit.answer(
      sample('Ana', status: .declined),
      .arrived,
      tableId: null,
    );
    expect(error?.code, ApiErrorCode.conflict);
  });

  test('does not undo what somebody else did meanwhile', () async {
    await cubit.refresh();
    for (final other in [
      sample('Ana', status: .accepted, tableId: 't2'),
      sample('Ana', status: .cancelled),
      null, // It is gone.
    ]) {
      repository.reservations.clear();
      if (other != null) {
        repository.reservations.add(other);
      }
      await cubit.refresh();
      final error = await cubit.answer(ana, .accepted, tableId: 't1');
      expect(error?.code, ApiErrorCode.conflict);
      expect(repository.reservations, [?other]);
    }
    // Neither if only the table is another one.
    repository.reservations.add(
      sample('Ana', status: .accepted, tableId: 't2'),
    );
    await cubit.refresh();
    final before = sample('Ana', status: .accepted, tableId: 't1');
    final error = await cubit.answer(before, .arrived, tableId: 't1');
    expect(error?.code, ApiErrorCode.conflict);
  });

  test('reports when the session has ended, also after closing', () async {
    final refusal = ApiError(code: .unauthorized, message: 'No.');
    repository.errors.add(refusal);
    await cubit.refresh();
    expect(refusals, 1);
    repository.errors.add(refusal);
    final last = cubit.answer(ana, .accepted, tableId: null);
    await cubit.close();
    await last;
    expect(refusals, 2);
  });

  testWidgets('asks more often without a connection', (tester) async {
    cubit.start();
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
    // Time passes, also if nothing happens.
    await tester.pump(cubit.refreshEvery);
    expect(repository.fetches, 4);
    unawaited(cubit.close()); // Stops the timer.
  });

  testWidgets('asks again soon if an answer did not arrive', (tester) async {
    cubit.start();
    repository.say(const LiveConnected());
    await tester.pump();
    final before = repository.fetches;
    repository.errors.add(offline);
    repository.announce(reservationsChangedEvent);
    await tester.pump();
    expect(cubit.state, _ready([ana], isOutdated: true));
    await tester.pump(cubit.pollEvery);
    expect(cubit.state, _ready([ana]));
    expect(repository.fetches, before + 2);
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, before + 2);
    unawaited(cubit.close()); // Stops the timer.
  });

  test('knows what still matters', () {
    final old = sample('Old', after: const Duration(hours: -13));
    final missed = sample('Missed', after: const Duration(hours: -1));
    final state = _ready([old, missed, ana]);
    expect(state.current, [missed, ana]);
    expect(state.waiting, 1); // Nobody can answer the others any more.
    expect(state.hasAny, isTrue);
    expect(_ready([old]).hasAny, isFalse);
  });

  test('expects those that are late or come this evening', () {
    ReservationDto accepted(String name, int hours) => sample(
      name,
      status: .accepted,
      after: Duration(hours: hours),
    );
    final late = accepted('Late', -1);
    final soon = accepted('Soon', 3);
    expect(
      _ready([
        accepted('Gone', -2),
        late,
        sample('Here', status: .arrived),
        ana,
        soon,
        accepted('Tomorrow', 24),
      ]).expected,
      [late, soon],
    );
  });

  test('knows what else is planned at a table', () {
    ReservationDto at(
      String name,
      int minutes, {
      ReservationStatus status = .accepted,
      String tableId = 't1',
    }) => sample(
      name,
      status: status,
      tableId: tableId,
      after: Duration(minutes: 120 + minutes),
    );
    final before = at('Before', -119, status: .arrived);
    final after = at('After', 119);
    final state = _ready([
      at('Long before', -120),
      before,
      ana,
      at('Declined', 0, status: .declined),
      at('Elsewhere', 0, tableId: 't2'),
      after,
      at('Long after', 120),
    ]);
    expect(state.othersAt('t1', ana), [before, after]);
    expect(state.othersAt('t1', after), [
      state.list.reservations.last,
    ], reason: 'Ana has no table yet.');
  });
}
