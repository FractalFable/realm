import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations/tavern_reservations.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');
final _day = ReservationDayDto(
  date: DateTime.utc(2026, 6, 19),
  times: const [1140],
);

void main() {
  late FakeReservationRepository repository;
  late ReservationTokenStore tokens;
  late List<MyReservationDto> stored;
  late int lost;
  setUp(() {
    repository = FakeReservationRepository([_day]);
    tokens = .inMemory();
    stored = [];
    lost = 0;
  });

  Future<ReservationFormCubit> open() async {
    final cubit = ReservationFormCubit(
      repository,
      tokens,
      onSent: stored.add,
      onLost: () => lost++,
    );
    addTearDown(() => unawaited(cubit.close()));
    await cubit.load();
    return cubit;
  }

  Future<bool> send(
    ReservationFormCubit cubit, {
    String name = 'Ana Example',
    String phone = '+1 555 010 0123',
    String email = '',
    String note = '',
    GuestLanguage language = .en,
  }) => cubit.send(
    at: DateTime.utc(2026, 6, 19, 19),
    guests: 4,
    name: name,
    phone: phone,
    email: email,
    note: note,
    language: language,
  );

  test('sends a wish as it is stored', () async {
    final cubit = await open();
    expect(cubit.state, ReservationFormReady([_day]));
    expect(await send(cubit, name: ' Ana ', note: 'By\nthe door'), isTrue);
    final sent = repository.sent.single;
    expect(
      (sent.name, sent.phone, sent.note),
      ('Ana', '+15550100123', 'By the door'),
    );
    expect(tokens.load(), [sent.token]);
    expect(stored.single.token, sent.token);
    expect(cubit.state, ReservationFormReady([_day]));
  });

  test('sends an address only to a venue that sends emails', () async {
    repository.channels = {.sms};
    expect(await send(await open(), email: 'not an address'), isTrue);
    expect(repository.sent.last.email, isNull);

    repository.channels = {.email, .sms};
    final cubit = await open();
    expect(
      cubit.state,
      ReservationFormReady([_day], channels: const {.email, .sms}),
    );
    expect(await send(cubit, email: 'a,b@example.com'), isFalse);
    expect(repository.sent, hasLength(1));
    expect(await send(cubit, email: ' '), isTrue);
    expect(repository.sent.last.email, isNull);
    expect(
      await send(cubit, email: ' Ana@Example.com ', language: .sl),
      isTrue,
    );
    final sent = repository.sent.last;
    expect((sent.email, sent.language), ('ana@example.com', GuestLanguage.sl));
    expect(
      cubit.state,
      ReservationFormReady([_day], channels: const {.email, .sms}),
    );
  });

  test('another language does not make it another wish', () async {
    repository.channels = {.email};
    final cubit = await open();
    repository.errors.addAll([_offline, _offline]);
    expect(await send(cubit, email: 'ana@example.com'), isFalse);
    expect(await send(cubit, email: 'ana@example.com', language: .de), isFalse);
    expect({for (final sent in repository.sent) sent.token}, hasLength(1));
    // If the first one never arrived, the answer comes in the language that the
    // guest reads now.
    expect(repository.sent.last.language, GuestLanguage.de);
    // Another address is another wish.
    expect(await send(cubit, email: 'eva@example.com'), isTrue);
    expect({for (final sent in repository.sent) sent.token}, hasLength(2));
  });

  test('sends nothing that is not right yet, and one at a time', () async {
    final cubit = await open();
    expect(await send(cubit, name: ' '), isFalse);
    expect(await send(cubit, phone: 'Ana'), isFalse);
    expect(await send(cubit, note: 'x' * 301), isFalse);
    expect(repository.sent, isEmpty);
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = send(cubit);
    expect(await send(cubit), isFalse);
    slow.complete();
    expect(await first, isTrue);
    expect(repository.sent, hasLength(1));
  });

  test('a wish whose answer got lost is still the same one', () async {
    final cubit = await open();
    repository.errors.addAll([
      _offline,
      ApiError(code: .rateLimited, message: 'Slow down.'),
    ]);
    expect(await send(cubit), isFalse);
    expect(
      cubit.state,
      ReservationFormReady([_day], refusal: _offline, isUnsure: true),
    );
    expect(tokens.load(), hasLength(1));
    expect(await send(cubit), isFalse);
    expect(await send(cubit), isTrue);
    expect({for (final sent in repository.sent) sent.token}, tokens.load());
    // The next one is another wish, also if it looks the same.
    expect(await send(cubit), isTrue);
    expect(tokens.load(), hasLength(2));
  });

  test('it is the same one also on a new page, or while it is sent', () async {
    final first = await open();
    repository.errors.add(_offline);
    expect(await send(first), isFalse);
    await first.close();
    final slow = Completer<void>();
    final second = await open();
    repository.delay = slow.future;
    final sending = send(second);
    repository.delay = null;
    final third = await open();
    expect(await send(third), isTrue);
    slow.complete();
    expect(await sending, isTrue);
    expect(repository.sent, hasLength(3));
    expect(repository.reservations, hasLength(1));
    expect(tokens.load(), hasLength(1));
    expect(tokens.unsure, isEmpty);
  });

  test('one that did arrive, and was cancelled, can be sent anew', () async {
    final cubit = await open();
    repository.errors.add(_offline);
    await send(cubit);
    expect(cubit.noticeArrival(), isFalse);
    final first = repository.sent.single;
    await repository.request(first);
    repository.answer(first.token, .cancelled);
    final mine = MyReservationsCubit(repository, tokens);
    await mine.refresh();
    await mine.close();
    expect(cubit.noticeArrival(), isTrue);
    expect(cubit.noticeArrival(), isFalse);
    expect(cubit.state, ReservationFormReady([_day]));
    expect(await send(cubit), isTrue);
    expect(stored.single.token, isNot(first.token));
    expect(stored.single.status, ReservationStatus.requested);
  });

  test(
    'one that was found while its answer got lost is not sent anew',
    () async {
      final cubit = await open();
      final lost = Completer<void>();
      repository
        ..errors.add(_offline)
        ..delay = lost.future;
      final sending = send(cubit);
      repository.delay = null;
      await repository.request(repository.sent.single);
      final mine = MyReservationsCubit(repository, tokens);
      await mine.refresh();
      await mine.close();
      lost.complete();
      expect(await sending, isTrue);
      expect(cubit.state, ReservationFormReady([_day]));
      expect(repository.reservations, hasLength(1));
      expect(tokens.load(), hasLength(1));
    },
  );

  test('a wish that the guest has changed is another one', () async {
    final cubit = await open();
    repository.errors.add(_offline);
    await send(cubit);
    await send(cubit, name: 'Bor');
    expect(tokens.load(), hasLength(2));
  });

  test(
    'a wish that got lost is the same one after another was refused',
    () async {
      final cubit = await open();
      repository.errors.addAll([
        _offline,
        ApiError(code: .conflict, message: 'No.'),
      ]);
      await send(cubit);
      await send(cubit, name: 'Bor');
      expect(await send(cubit), isTrue);
      expect(repository.sent.last.token, repository.sent.first.token);
      expect(tokens.load(), [repository.sent.first.token]);
    },
  );

  test('one that is refused elsewhere has not arrived', () async {
    final first = await open();
    final slow = Completer<void>();
    repository
      ..errors.add(ApiError(code: .conflict, message: 'No.'))
      ..delay = slow.future;
    final sending = send(first);
    await first.close();
    repository.delay = null;
    final second = await open();
    repository.errors.add(_offline);
    expect(await send(second), isFalse);
    slow.complete();
    expect(await sending, isFalse);
    expect(lost, 1);
    expect(second.noticeArrival(), isFalse);
  });

  test('forgets a wish that was refused, and looks at the times', () async {
    final cubit = await open();
    final refusal = ApiError(
      code: .conflict,
      message: 'No.',
      fieldErrors: const {'at': 'unavailable'},
    );
    repository
      ..errors.add(refusal)
      ..days = [];
    expect(await send(cubit), isFalse);
    expect(tokens.load(), isEmpty);
    expect(stored, isEmpty);
    expect(cubit.state, ReservationFormReady(const [], refusal: refusal));
  });

  test('a wish arrives also if the guest has left the page', () async {
    final cubit = await open();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final sending = send(cubit);
    await cubit.close();
    slow.complete();
    expect(await sending, isTrue);
    expect(stored, hasLength(1));
    expect(lost, 0);
  });

  test('can load again after a failure', () async {
    repository.errors.add(_offline);
    final cubit = await open();
    expect(cubit.state, ReservationFormFailure(_offline));
    expect(await send(cubit), isFalse);
    await cubit.load();
    expect(cubit.state, ReservationFormReady([_day]));
  });
}
