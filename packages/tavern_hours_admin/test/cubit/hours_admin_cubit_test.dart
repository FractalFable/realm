import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final _week = {
  Weekday.monday: [OpeningPeriod.parse(opens: '10:00', closes: '22:00')],
};
final _before = OpeningHoursDto(weekly: _week);
final _christmas = SpecialDayDto(date: DateTime.utc(2026, 12, 25));

void main() {
  late FakeHoursAdminRepository repository;
  late int refusals;
  setUp(() {
    repository = FakeHoursAdminRepository(_before);
    refusals = 0;
  });
  HoursAdminCubit build() =>
      HoursAdminCubit(repository, onRefused: () => refusals++);
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final forbidden = ApiError(code: .forbidden, message: 'No.');

  blocTest<HoursAdminCubit, HoursAdminState>(
    'fails, then recovers on retry',
    setUp: () => repository.errors.add(offline),
    build: build,
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const HoursAdminLoading(),
      HoursAdminFailure(offline),
      const HoursAdminLoading(),
      HoursAdminReady(_before),
    ],
  );

  blocTest<HoursAdminCubit, HoursAdminState>(
    'has each change once it is saved',
    build: build,
    act: (cubit) async {
      await cubit.load();
      final added = await cubit.changeSpecialDays(.new(add: [_christmas]));
      expect(added.isOk, isTrue);
      expect((await cubit.saveWeek(.new(const {}))).isOk, isTrue);
      await cubit.changeSpecialDays(.new(remove: [_christmas.date]));
    },
    skip: 2, // Loading, and what was there.
    expect: () => [
      HoursAdminReady(_before.copyWith(specialDays: [_christmas])),
      HoursAdminReady(OpeningHoursDto(specialDays: [_christmas])),
      HoursAdminReady(OpeningHoursDto()),
    ],
  );

  blocTest<HoursAdminCubit, HoursAdminState>(
    'looks again after an error, and keeps the last hours if that fails too',
    build: build,
    act: (cubit) async {
      await cubit.load();
      repository.errors.addAll([offline, offline]);
      expect((await cubit.saveWeek(.new(const {}))).errorOrNull, offline);
      expect(cubit.state, HoursAdminReady(_before));
      repository
        ..errors.add(offline)
        ..hours = OpeningHoursDto(specialDays: [_christmas]);
      await cubit.saveWeek(.new(const {}));
    },
    skip: 2, // Loading, and what was there.
    expect: () => [
      HoursAdminReady(OpeningHoursDto(specialDays: [_christmas])),
    ],
    verify: (_) => expect(refusals, 0),
  );

  test('a refusal counts also after closing', () async {
    final cubit = build();
    repository.errors.add(forbidden);
    final saved = cubit.saveWeek(.new(const {}));
    await cubit.close();
    await saved;
    await cubit.load();
    expect(refusals, 1);
  });
}
