import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

final _monday = DateTime.utc(2026, 12, 28);

OpeningPeriod _hours(String starts, String ends) =>
    OpeningPeriod.parse(opens: starts, closes: ends);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late String ana;
  late String boss;
  Future<ScheduleDto> week([DateTime? firstDay]) async =>
      (await venue.waiter.call(
        getSchedule,
        ScheduleRequest(firstDay ?? _monday),
      )).valueOrNull!;
  setUp(() async {
    venue = await openVenue(postgres);
    final people = (await week()).people;
    ana = people.singleWhere((p) => p.displayName == 'Ana').accountId;
    boss = people.singleWhere((p) => p.displayName == null).accountId;
  });

  Future<ApiResult<void>> save(
    String starts,
    String ends, {
    String? who,
    int day = 0,
    String? name,
    String? id,
  }) => venue.boss.call(
    saveShift,
    SaveShiftRequest(
      id: id,
      accountId: who ?? ana,
      day: _monday.add(Duration(days: day)),
      name: name,
      hours: _hours(starts, ends),
    ),
  );
  Future<ApiResult<void>> saveType(
    String name, {
    String starts = '16:00',
    String? id,
  }) => venue.boss.call(
    saveShiftType,
    SaveShiftTypeRequest(id: id, name: name, hours: _hours(starts, '00:00')),
  );
  void expectError(
    ApiResult<Object?> result,
    ApiErrorCode code, [
    Map<String, String>? fields,
  ]) {
    expect(result.errorOrNull?.code, code);
    if (fields != null) {
      expect(result.errorOrNull!.fieldErrors, fields);
    }
  }

  test('all staff see the seven days, in order', () async {
    await save('18:00', '02:00', day: 6, name: ' Evening ');
    await save('16:00', '00:00');
    await save('08:00', '16:00', who: boss);
    await save('08:00', '16:00', day: -1);
    await save('08:00', '16:00', day: 7);
    final schedule = await week();
    expect(schedule.firstDay, _monday);
    expect(
      [
        for (final s in schedule.shifts)
          (s.accountId, s.day.day, s.name, '${s.hours}'),
      ],
      [
        (boss, 28, null, 'OpeningPeriod(08:00-16:00)'),
        (ana, 28, null, 'OpeningPeriod(16:00-00:00)'),
        (ana, 3, 'Evening', 'OpeningPeriod(18:00-02:00)'),
      ],
    );
    expect(schedule.shifts.last.day, DateTime.utc(2027, 1, 3));
  });

  test('only admins change shifts, and guests see none', () async {
    await save('08:00', '16:00');
    await saveType('Evening');
    final before = await week();
    final shift = before.shifts.single;
    final type = before.types.single;
    final changes = <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(
        saveShift,
        SaveShiftRequest(
          id: null,
          accountId: ana,
          day: DateTime.utc(2027),
          name: null,
          hours: shift.hours,
        ),
      ),
      (who) => who.call(deleteShift, ShiftIdRequest(shift.id)),
      (who) => who.call(
        saveShiftType,
        SaveShiftTypeRequest(id: null, name: 'Night', hours: type.hours),
      ),
      (who) => who.call(deleteShiftType, ShiftIdRequest(type.id)),
    ];
    for (final change in changes) {
      expectError(await change(venue.waiter), .forbidden);
      expectError(await change(venue.guest), .unauthorized);
    }
    expectError(
      await venue.guest.call(getSchedule, ScheduleRequest(_monday)),
      .unauthorized,
    );
    expect(await week(), before);
  });

  test('nobody works twice at the same time', () async {
    await save('18:00', '02:00');
    const overlap = {'hours': 'overlap'};
    expectError(await save('17:00', '18:01'), .conflict, overlap);
    // The night before runs into this one.
    expectError(await save('01:59', '05:00', day: 1), .conflict, overlap);
    expect((await save('02:00', '05:00', day: 1)).isOk, isTrue);
    expect((await save('12:00', '18:00')).isOk, isTrue);
    expect((await save('18:00', '02:00', who: boss)).isOk, isTrue);

    // Moving a shift does not collide with itself, but with others.
    final shift = (await week()).shifts.firstWhere(
      (s) => s.accountId == ana && s.hours.opens == '18:00',
    );
    expect((await save('19:00', '01:00', id: shift.id)).isOk, isTrue);
    expectError(await save('17:00', '01:00', id: shift.id), .conflict, overlap);
    expectError(
      await save('19:00', '01:00', id: shift.id, who: boss),
      .conflict,
      overlap,
    );
  });

  test('changes at the same time get an answer each', () async {
    const overlap = {'hours': 'overlap'};
    for (var day = 0; day < 4; day++) {
      final results = await Future.wait([
        for (var i = 0; i < 4; i++) save('08:00', '16:00', day: day),
      ]);
      expect(results.where((result) => result.isOk), hasLength(1));
      for (final result in results.where((result) => !result.isOk)) {
        expectError(result, .conflict, overlap);
      }
      // Two admins swap people, and each shift is in the way of the other.
      await save('08:00', '16:00', day: day, who: boss);
      final shifts = (await week()).shifts.where((s) => s.day.day == 28 + day);
      final swaps = await Future.wait([
        for (final s in shifts)
          save(
            '08:00',
            '16:00',
            day: day,
            id: s.id,
            who: s.accountId == ana ? boss : ana,
          ),
      ]);
      expect(swaps, hasLength(2));
      for (final swap in swaps) {
        expectError(swap, .conflict, overlap);
      }
    }
  });

  test('changes and deletes a shift', () async {
    await save('08:00', '16:00', name: 'Morning');
    final id = (await week()).shifts.single.id;
    expect(
      (await save('09:00', '17:00', id: id, day: 2, who: boss)).isOk,
      true,
    );
    final changed = (await week()).shifts.single;
    expect(
      changed,
      ShiftDto(
        id: id,
        accountId: boss,
        day: DateTime.utc(2026, 12, 30),
        name: null,
        hours: _hours('09:00', '17:00'),
      ),
    );
    final request = ShiftIdRequest(id);
    expect((await venue.boss.call(deleteShift, request)).isOk, isTrue);
    expectError(await venue.boss.call(deleteShift, request), .notFound);
    expectError(await save('09:00', '17:00', id: id), .notFound);
    expect((await week()).shifts, isEmpty);
  });

  test('someone who left keeps old shifts and gets no new ones', () async {
    await save('08:00', '16:00');
    await venue.boss.call(
      updateStaff,
      UpdateStaffRequest.setDisabled(ana, isDisabled: true),
    );
    Future<ScheduleDto> seen(DateTime day) async =>
        (await venue.boss.call(getSchedule, ScheduleRequest(day))).valueOrNull!;
    final schedule = await seen(_monday);
    expect(schedule.shifts, hasLength(1));
    expect(
      schedule.people.singleWhere((p) => p.accountId == ana).isActive,
      isFalse,
    );
    final next = await seen(_monday.add(const Duration(days: 7)));
    expect(next.people.map((p) => p.accountId), [boss]);
    expectError(await save('08:00', '16:00', day: 1), .notFound, {
      'accountId': 'notFound',
    });
  });

  test('types are sorted, unique, and leave shifts alone', () async {
    await saveType('Evening');
    await saveType(' Morning ', starts: '08:00');
    await save('16:00', '00:00', name: 'Evening');
    expectError(await saveType('Evening'), .conflict, {'name': 'taken'});
    final types = (await week()).types;
    expect(types.map((type) => type.name), ['Morning', 'Evening']);
    final evening = types.last.id;
    expectError(await saveType('Morning', id: evening), .conflict);
    expect((await saveType('Night', starts: '20:00', id: evening)).isOk, true);
    expect((await week()).types.last.hours, _hours('20:00', '00:00'));
    final request = ShiftIdRequest(evening);
    expect((await venue.boss.call(deleteShiftType, request)).isOk, isTrue);
    expectError(await venue.boss.call(deleteShiftType, request), .notFound);
    final after = await week();
    expect(after.types.single.name, 'Morning');
    expect(after.shifts.single.name, 'Evening');
    expect(after.shifts.single.hours, _hours('16:00', '00:00'));
  });

  test('refuses bad input', () async {
    const badName = {'name': 'invalid'};
    expectError(
      await save('08:00', '16:00', name: 'x' * 41),
      .validationFailed,
      badName,
    );
    expectError(await saveType(' '), .validationFailed, badName);
    expectError(await save('08:00', '16:00', day: -9999), .validationFailed, {
      'day': 'invalid',
    });
    expectError(
      await venue.waiter.call(getSchedule, ScheduleRequest(DateTime.utc(1999))),
      .validationFailed,
    );
    expect((await week(DateTime.utc(9999, 12, 31))).shifts, isEmpty);
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      expectError(await save('08:00', '16:00', id: id), .notFound);
      expectError(await save('08:00', '16:00', who: id), .notFound);
      expectError(await saveType('Evening', id: id), .notFound);
    }
    final after = await week();
    expect([...after.shifts, ...after.types], isEmpty);
  });

  test('adding shifts keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0006') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> open(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    final before = await open(old);
    final menu = readMenuFile(File('example/menu.json'));
    await before.menu.replace(menu);
    await before.auth.newSetupToken();
    await before.close();

    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    final schedule = await after.shifts.load(ScheduleRequest(_monday));
    expect(schedule.valueOrNull!.shifts, isEmpty);
  });

  test('the database refuses bad rows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    Future<Object?> add(String values) => pool.execute(
      'INSERT INTO shifts (account_id, day, name, starts_at, ends_at) '
      "VALUES ('$ana', $values)",
    );
    await add("'2026-12-28', NULL, 0, 0"); // Around the clock.
    for (final values in [
      "'2026-12-28', NULL, 600, 660",
      "'2026-12-30', ' ', 0, 60",
      "'2026-12-30', NULL, 1440, 60",
      "'2026-12-30', NULL, 0, -1",
      "'1999-12-31', NULL, 0, 60",
    ]) {
      await expectLater(add(values), throwsA(anything), reason: values);
    }
  });
}
