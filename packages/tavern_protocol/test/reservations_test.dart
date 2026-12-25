import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

void main() {
  final token = OrderToken.random();
  final at = DateTime.utc(2026, 6, 19, 19, 30);
  final request = RequestReservationRequest(
    token: token,
    at: at,
    guests: 4,
    name: 'Ana Example',
    phone: '+15550100123',
    note: 'By the window',
  );
  final reservation = ReservationDto(
    id: 'a',
    at: at,
    guests: 4,
    name: 'Ana Example',
    phone: '+15550100123',
    note: null,
    status: .accepted,
    tableId: 't',
  );
  Map<String, Object?> wire(Map<String, Object?> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, Object?>;
  Matcher names(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  test('times survive the wire', () {
    final times = ReservationTimesDto([
      ReservationDayDto(date: DateTime.utc(2026, 6, 19), times: [0, 1170]),
    ]);
    final json = wire(times.toJson());
    expect(json, {
      'days': [
        {
          'date': '2026-06-19',
          'times': ['00:00', '19:30'],
        },
      ],
    });
    expect(ReservationTimesDto.fromJson(json), times);
    expect(times, isNot(ReservationTimesDto(const [])));
  });

  test('what guests send survives the wire', () {
    final json = wire(request.toJson());
    expect(json['at'], '2026-06-19T19:30');
    expect(RequestReservationRequest.fromJson(json).toJson(), request.toJson());
    final mine = MyReservationsRequest.fromJson(
      wire(MyReservationsRequest([token]).toJson()),
    );
    expect(mine.tokens, [token]);
    final cancel = CancelReservationRequest.fromJson(
      wire(CancelReservationRequest(token).toJson()),
    );
    expect(cancel.token, token);
  });

  test('what guests see survives the wire, without who they are', () {
    final mine = MyReservationsDto([
      MyReservationDto(token: token, at: at, guests: 4, status: .requested),
    ]);
    expect(MyReservationsDto.fromJson(wire(mine.toJson())), mine);
    expect(mine, isNot(MyReservationsDto(const [])));
    expect(mine.reservations.single.toJson().keys, [
      'token',
      'at',
      'guests',
      'status',
    ]);
  });

  test('what staff see and say survives the wire', () {
    final list = ReservationListDto(
      now: DateTime.utc(2026, 6, 19, 12, 5),
      reservations: [reservation],
      tables: const [
        ReservationTableDto(
          id: 't',
          table: GuestTableDto(name: '12', zone: 'Terrace'),
        ),
      ],
    );
    expect(ReservationListDto.fromJson(wire(list.toJson())), list);
    expect('$reservation', isNot(contains('Ana')));
    expect('$reservation', isNot(contains('555')));
    for (final tableId in ['t', null]) {
      final answer = AnswerReservationRequest(
        id: 'a',
        status: .accepted,
        tableId: tableId,
      );
      final got = AnswerReservationRequest.fromJson(wire(answer.toJson()));
      expect(
        (got.id, got.status, got.tableId),
        ('a', ReservationStatus.accepted, tableId),
      );
    }
  });

  test('names the bad field, and never says what a guest typed', () {
    for (final (field, value) in [
      ('token', 'short'),
      ('at', '2026-06-19'),
      ('at', '2026-06-31T19:30'),
      ('at', '2026-06-19T19:30:00'),
      ('at', null),
      ('guests', 0),
      ('guests', maxReservationGuests + 1),
      ('guests', 2.5),
      ('name', ' Ana Example'),
      ('name', ''),
      ('phone', '+1 555 010 0123'), // Only as it is stored.
      ('phone', 'Ana Example'),
      ('note', 'a\nb'),
      ('note', 'x' * 301),
    ]) {
      expect(
        () => RequestReservationRequest.fromJson({
          ...request.toJson(),
          field: value,
        }),
        names(field),
        reason: '$field: $value',
      );
    }
    for (final field in ['name', 'phone', 'note']) {
      for (final value in <Object>[
        '\u202eAna',
        ['Ana'],
        {'Ana': 1},
      ]) {
        expect(
          () => RequestReservationRequest.fromJson({
            ...request.toJson(),
            field: value,
          }),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', field)
                .having((e) => '$e', 'text', isNot(contains('Ana'))),
          ),
        );
      }
    }
    expect(
      () => MyReservationsRequest(List.filled(11, token)),
      names('tokens'),
    );
    expect(
      () => ReservationDto.fromJson({...reservation.toJson(), 'status': 'no'}),
      names('status'),
    );
    expect(
      () => ReservationDayDto.fromJson({
        'date': '2026-06-19',
        'times': ['24:00'],
      }),
      names('times'),
    );
  });
}
