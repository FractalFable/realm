import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

final _week = {
  Weekday.friday: [_period('10:00', '14:00'), _period('17:00', '02:00')],
};

DateTime _december(int day) => DateTime.utc(2026, 12, day);

SpecialDayDto _day(int day, {String? opens, String? closes, String? note}) =>
    SpecialDayDto(
      date: _december(day),
      periods: [if (opens != null) _period(opens, closes!)],
      note: note == null ? null : LocalizedText({'en': note}),
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<OpeningHoursDto> seen() async => (await venue.guest.call(
    getOpeningHours,
    const EmptyPayload(),
  )).valueOrNull!;
  Future<ApiError?> change({
    List<int> remove = const [],
    List<SpecialDayDto> add = const [],
  }) async => (await venue.boss.call(
    changeSpecialDays,
    ChangeSpecialDaysRequest(remove: remove.map(_december).toList(), add: add),
  )).errorOrNull;

  test('guests see the hours that an admin saved', () async {
    // Also before the venue has a name of its own.
    expect((await seen()).isEmpty, isTrue);
    final special = [_day(24, opens: '10:00', closes: '14:00'), _day(25)];
    expect(await change(add: special), isNull);
    final saved = await venue.boss.call(
      saveWeeklyHours,
      SaveWeeklyHoursRequest(_week),
    );
    expect(saved.isOk, isTrue);
    expect(await seen(), OpeningHoursDto(weekly: _week, specialDays: special));

    await venue.boss.call(saveWeeklyHours, SaveWeeklyHoursRequest(const {}));
    expect(await seen(), OpeningHoursDto(specialDays: special));
  });

  test('saving keeps the name and the logo', () async {
    final before = readVenueFile(File('example/example_venue.json'));
    await venue.database.venue.replace(before);
    await venue.boss.call(saveWeeklyHours, SaveWeeklyHoursRequest(_week));
    expect(
      await venue.database.venue.load(),
      Venue(
        branding: before.branding,
        openingHours: before.openingHours.copyWith(weekly: _week),
      ),
    );
  });

  test('special days change, move and go', () async {
    await change(add: [_day(24), _day(25), _day(26)]);
    final changed = _day(24, opens: '08:00', closes: '12:00', note: 'Short');
    expect(await change(remove: [24, 25], add: [changed, _day(27)]), isNull);
    expect((await seen()).specialDays, [changed, _day(26), _day(27)]);
    // Somebody else can have deleted one already.
    expect(await change(remove: [1, 24, 26, 27]), isNull);
    expect((await seen()).isEmpty, isTrue);
  });

  test('two months can have a long reason in every language', () async {
    final note = LocalizedText({
      for (final language in GuestLanguage.values)
        language.name: 'č' * maxMenuNameLength,
    });
    final days = [
      for (var i = 0; i < maxSpecialDaysAtOnce; i++)
        SpecialDayDto(date: DateTime.utc(2027, 7, 1 + i), note: note),
    ];
    expect(await change(add: days), isNull);
    expect((await seen()).specialDays, days);
  });

  test('refuses what does not fit, and then changes nothing', () async {
    final before = [_day(24, opens: '20:00', closes: '04:00'), _day(26)];
    await change(add: before);
    for (final (add, code, field) in [
      ([_day(23), _day(26)], ApiErrorCode.conflict, 'date'),
      (
        [_day(25, opens: '03:00', closes: '12:00')],
        ApiErrorCode.conflict,
        'periods',
      ),
      ([_day(27, note: 'a\nb')], ApiErrorCode.validationFailed, 'note'),
    ]) {
      final error = await change(remove: field == 'date' ? [24] : [], add: add);
      expect(error?.code, code);
      expect(error!.fieldErrors.keys, [field]);
      expect((await seen()).specialDays, before);
    }
  });

  test('changes at once leave one of them whole', () async {
    final weeks = [
      for (final closes in ['20:00', '21:00', '22:00', '23:00'])
        {
          for (final day in Weekday.values) day: [_period('10:00', closes)],
        },
    ];
    final results = await Future.wait([
      for (final week in weeks)
        venue.boss.call(saveWeeklyHours, SaveWeeklyHoursRequest(week)),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect([
      for (final week in weeks) OpeningHoursDto(weekly: week),
    ], contains(await seen()));
  });

  test('only admins change them', () async {
    for (final request in <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(saveWeeklyHours, SaveWeeklyHoursRequest(_week)),
      (who) => who.call(
        changeSpecialDays,
        ChangeSpecialDaysRequest(add: [_day(25)]),
      ),
    ]) {
      expect(
        (await request(venue.waiter)).errorOrNull?.code,
        ApiErrorCode.forbidden,
      );
      expect(
        (await request(venue.guest)).errorOrNull?.code,
        ApiErrorCode.unauthorized,
      );
    }
    expect((await seen()).isEmpty, isTrue);
  });
}
