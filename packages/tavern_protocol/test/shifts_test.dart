import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _evening = OpeningPeriod.parse(opens: '18:00', closes: '02:00');
final _day = DateTime.utc(2026, 12, 28);
final _type = ShiftTypeDto(id: 't1', name: 'Evening', hours: _evening);
final _shift = ShiftDto(
  id: 's1',
  accountId: 'a1',
  day: _day,
  name: 'Evening',
  hours: _evening,
);
const _ana = ShiftPersonDto(
  accountId: 'a1',
  displayName: 'Ana',
  isActive: true,
);

ScheduleDto _schedule({
  DateTime? firstDay,
  List<ShiftPersonDto> people = const [_ana],
  List<ShiftTypeDto>? types,
  List<ShiftDto>? shifts,
}) => ScheduleDto(
  firstDay: firstDay ?? _day,
  people: people,
  types: types ?? [_type],
  shifts: shifts ?? [_shift],
);

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) => endpoint.decodeRequest(
  jsonDecode(jsonEncode(endpoint.encodeRequest(body))) as Map<String, Object?>,
);

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('a schedule survives the trip', () {
    final schedule = _schedule(
      people: const [
        _ana,
        ShiftPersonDto(accountId: 'a2', displayName: null, isActive: false),
      ],
      shifts: [
        _shift,
        ShiftDto(
          id: 's2',
          accountId: 'a2',
          day: _day,
          name: null,
          hours: _evening,
        ),
      ],
    );
    final json =
        jsonDecode(jsonEncode(schedule.toJson())) as Map<String, Object?>;
    expect(ScheduleDto.fromJson(json), schedule);
    expect(ScheduleDto.fromJson(json).hashCode, schedule.hashCode);
  });

  test('schedules that differ in anything are not equal', () {
    for (final other in [
      _schedule(firstDay: DateTime.utc(2027)),
      _schedule(people: const []),
      _schedule(types: const []),
      _schedule(shifts: const []),
    ]) {
      expect(other, isNot(_schedule()));
    }
  });

  test('a damaged shift names the field', () {
    for (final (field, value, name) in [
      ('id', null, 'id'),
      ('accountId', 1, 'accountId'),
      ('day', '2026-02-30', 'day'),
      ('day', '2026-12-28T10:00:00Z', 'day'),
      ('day', null, 'day'),
      ('name', 3, 'name'),
      ('starts', '24:00', 'starts'),
      ('ends', '2:00', 'ends'),
      ('ends', null, 'ends'),
    ]) {
      expect(
        () => ShiftDto.fromJson({..._shift.toJson(), field: value}),
        _refuses(name),
        reason: '$field: $value',
      );
    }
    expect(
      () => ShiftPersonDto.fromJson({..._ana.toJson(), 'isActive': 'yes'}),
      _refuses('isActive'),
    );
    expect(
      () => ShiftTypeDto.fromJson({..._type.toJson(), 'name': null}),
      _refuses('name'),
    );
  });

  test('requests survive the trip', () {
    for (final (id, name) in [(null, null), ('s1', 'Evening')]) {
      final sent = _send(
        saveShift,
        SaveShiftRequest(
          id: id,
          accountId: 'a1',
          day: _day,
          name: name,
          hours: _evening,
        ),
      );
      expect(
        (sent.id, sent.accountId, sent.day, sent.name, sent.hours),
        (id, 'a1', _day, name, _evening),
      );
    }
    for (final id in [null, 't1']) {
      final type = _send(
        saveShiftType,
        SaveShiftTypeRequest(id: id, name: 'Evening', hours: _evening),
      );
      expect((type.id, type.name, type.hours), (id, 'Evening', _evening));
    }
    expect(_send(getSchedule, ScheduleRequest(_day)).firstDay, _day);
    expect(_send(deleteShift, const ShiftIdRequest('s1')).id, 's1');
    expect(_send(deleteShiftType, const ShiftIdRequest('t1')).id, 't1');
  });
}
