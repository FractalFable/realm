import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations/tavern_reservations.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');

void main() {
  late FakeReservationRepository repository;
  late ReservationTokenStore tokens;
  setUp(() {
    repository = FakeReservationRepository();
    tokens = .inMemory();
  });

  MyReservationDto add(
    ReservationStatus status, {
    int day = 19,
    bool isKept = true,
  }) {
    final token = OrderToken.random();
    if (isKept) {
      tokens.add(token);
    }
    return repository.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, day, 19),
      guests: 4,
      status: status,
    );
  }

  MyReservationsCubit open() {
    final cubit = MyReservationsCubit(repository, tokens);
    addTearDown(() => unawaited(cubit.close()));
    return cubit;
  }

  test('asks nothing for a guest without reservations', () async {
    final cubit = open();
    await cubit.refresh();
    expect(repository.fetches, 0);
    expect(cubit.state.next, isNull);
  });

  test('knows the next one that may still take place', () async {
    add(.declined, day: 18);
    final next = add(.accepted);
    final cubit = open();
    await cubit.refresh();
    expect(cubit.state.reservations, hasLength(2));
    expect(cubit.state.next, next);
  });

  testWidgets('looks for an answer while one is open', (tester) async {
    final asked = add(.requested);
    final cubit = open();
    await cubit.refresh();
    repository.answer(asked.token, .accepted);
    await tester.pump(cubit.interval);
    expect(cubit.state.next!.status, ReservationStatus.accepted);
    // Staff can take back their word.
    repository.answer(asked.token, .declined);
    await tester.pump(cubit.interval);
    expect(cubit.state.next, isNull);
    await tester.pump(cubit.interval * 3);
    expect(repository.fetches, 3);
  });

  testWidgets('tries again without the server, and keeps what it knows', (
    tester,
  ) async {
    add(.requested);
    final cubit = open();
    repository.errors.add(_offline);
    await cubit.refresh();
    expect(cubit.state.reservations, isEmpty);
    await tester.pump(cubit.interval);
    expect(cubit.state.reservations, hasLength(1));
    repository.errors.add(_offline);
    await cubit.refresh();
    expect(cubit.state.reservations, hasLength(1));
    await cubit.close();
  });

  testWidgets(
    'forgets those that are gone, but not one that may still arrive',
    (tester) async {
      final kept = add(.declined);
      tokens.add(.random());
      final late = RequestReservationRequest(
        token: .random(),
        at: DateTime.utc(2026, 6, 19, 19),
        guests: 4,
        name: 'Ana Example',
        phone: '+15550100123',
      );
      tokens
        ..add(late.token)
        ..unsure[late.token] = late;
      final cubit = open();
      await cubit.refresh();
      expect(tokens.load(), [kept.token, late.token]);
      await repository.request(late);
      await tester.pump(cubit.interval);
      expect(cubit.state.next!.token, late.token);
      expect(tokens.unsure, isEmpty);
      await cubit.close();
    },
  );

  test('an older answer does not hide a new reservation', () async {
    add(.accepted, day: 20);
    final cubit = open();
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final refreshing = cubit.refresh();
    final sent = add(.requested, isKept: false);
    cubit.put(sent);
    slow.complete();
    await refreshing;
    expect(cubit.state.next, sent);
    expect(cubit.state.reservations, hasLength(2));
  });

  test('cancels once, however often the guest taps', () async {
    final asked = add(.accepted);
    final cubit = open();
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final cancelling = cubit.cancel(asked.token);
    expect(cubit.state.cancelling, {asked.token});
    expect(await cubit.cancel(asked.token), isNull);
    slow.complete();
    expect(await cancelling, isNull);
    expect(cubit.state.cancelling, isEmpty);
    expect(cubit.state.reservations.single.status, ReservationStatus.cancelled);
  });

  test('says why it could not cancel, and looks again', () async {
    final asked = add(.accepted);
    final cubit = open();
    await cubit.refresh();
    repository.answer(asked.token, .arrived);
    final refused = ApiError(code: .conflict, message: 'No.');
    repository.errors.add(refused);
    expect(await cubit.cancel(asked.token), refused);
    await pumpEventQueue();
    expect(cubit.state.reservations.single.status, ReservationStatus.arrived);
  });
}
