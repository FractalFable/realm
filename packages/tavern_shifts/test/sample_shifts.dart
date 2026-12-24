import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_shifts/tavern_shifts.dart';

/// A Wednesday.
final today = DateTime(2026, 12, 30, 15);
final monday = DateTime.utc(2026, 12, 28);

final offline = ApiError(code: .networkError, message: 'Offline.');
final overlap = ApiError(
  code: .conflict,
  message: 'Overlap.',
  fieldErrors: const {'hours': 'overlap'},
);

OpeningPeriod hours(String starts, String ends) =>
    OpeningPeriod.parse(opens: starts, closes: ends);

ShiftDto shift(
  String id, {
  int day = 0,
  String who = 'ana',
  String starts = '08:00',
  String ends = '16:00',
  String? name,
}) => ShiftDto(
  id: id,
  accountId: who,
  day: monday.add(Duration(days: day)),
  name: name,
  hours: hours(starts, ends),
);

FakeShiftRepository sampleRepository() => FakeShiftRepository(
  people: const [
    ShiftPersonDto(accountId: 'ana', displayName: 'Ana', isActive: true),
    ShiftPersonDto(accountId: 'bor', displayName: 'Bor', isActive: true),
    ShiftPersonDto(accountId: 'old', displayName: 'Cene', isActive: false),
    ShiftPersonDto(accountId: 'boss', displayName: null, isActive: true),
  ],
  types: [
    ShiftTypeDto(id: 'eve', name: 'Evening', hours: hours('18:00', '01:30')),
  ],
  shifts: [
    shift('s1', name: 'Morning'),
    shift('s2', who: 'bor', starts: '16:00', ends: '00:00'),
    shift('s3', day: 2, who: 'old'),
    shift('later', day: 7),
  ],
);
