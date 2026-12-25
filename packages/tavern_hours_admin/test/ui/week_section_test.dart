import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'pump_hours.dart';

void main() {
  late FakeHoursAdminRepository repository;
  setUp(
    () => repository = FakeHoursAdminRepository(
      OpeningHoursDto(
        weekly: {
          Weekday.monday: [period('10:00', '22:00')],
          Weekday.friday: [period('10:00', '14:00'), period('17:00', '02:00')],
          Weekday.sunday: [period('00:00', '00:00')],
        },
      ),
    ),
  );
  final offline = ApiError(code: .networkError, message: 'Offline.');

  testWidgets('shows the week, and closed days as closed', (tester) async {
    await pumpHours(tester, repository);
    expect(find.text('10:00–22:00'), findsOneWidget);
    expect(find.text('10:00–14:00, 17:00–02:00'), findsOneWidget);
    expect(find.text('24 hours'), findsOneWidget);
    expect(find.text('Closed'), findsNWidgets(4));
  });

  testWidgets('without hours, no day counts as closed', (tester) async {
    repository.hours = OpeningHoursDto();
    await pumpHours(tester, repository);
    expect(find.textContaining('There are no hours yet'), findsOneWidget);
    expect(find.text('Closed'), findsNothing);
  });

  testWidgets('changes several days at once, and keeps the others', (
    tester,
  ) async {
    await pumpHours(tester, repository);
    await tap(tester, 'day_tuesday');
    await tap(tester, 'open_switch');
    await tap(tester, 'save_button');
    expect(find.text('Such as 16:00'), findsNWidgets(2));
    await enter(tester, 'opens_0_field', '16');
    await enter(tester, 'closes_0_field', '1.30');
    expect(find.text('Closes the next day.'), findsOneWidget);
    await tap(tester, 'also_wednesday');
    await tap(tester, 'also_thursday');
    await tap(tester, 'also_thursday');
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    final before = repository.hours.weekly;
    await tap(tester, 'save_button');
    expect(control('dialog'), findsNothing);
    final hours = [period('16:00', '01:30')];
    expect(
      repository.hours,
      OpeningHoursDto(
        weekly: {...before, Weekday.tuesday: hours, Weekday.wednesday: hours},
      ),
    );
    expect(find.text('16:00–01:30'), findsNWidgets(2));
  });

  testWidgets('adds and removes hours, and closes a day', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'day_friday');
    await tap(tester, 'remove_period_0');
    expect(control('remove_period_0'), findsNothing); // Only the switch closes.
    await tap(tester, 'add_period_button');
    await enter(tester, 'opens_1_field', '09:00');
    await enter(tester, 'closes_1_field', '11:00');
    await tap(tester, 'save_button');
    expect(repository.hours.weekly[Weekday.friday], [
      period('09:00', '11:00'),
      period('17:00', '02:00'),
    ]);
    await tap(tester, 'day_friday');
    await tap(tester, 'open_switch');
    await tap(tester, 'save_button');
    expect(repository.hours.weekly.keys, [Weekday.monday, Weekday.sunday]);
  });

  testWidgets('says so if a night runs into the next day', (tester) async {
    await pumpHours(tester, repository);
    final before = repository.hours;
    await tap(tester, 'day_saturday');
    await tap(tester, 'open_switch');
    await enter(tester, 'opens_0_field', '20:00');
    await enter(tester, 'closes_0_field', '02:00');
    await tap(tester, 'save_button');
    expect(find.textContaining('hours overlap'), findsOneWidget);
    expect(repository.hours, before);
    await enter(tester, 'closes_0_field', '00:00');
    await tap(tester, 'save_button');
    expect(repository.hours.weekly[Weekday.saturday], [
      period('20:00', '00:00'),
    ]);
  });

  testWidgets('says so if Sunday night runs into Monday', (tester) async {
    await pumpHours(tester, repository);
    final before = repository.hours;
    await tap(tester, 'day_sunday');
    await enter(tester, 'opens_0_field', '20:00');
    await enter(tester, 'closes_0_field', '10:30');
    await tap(tester, 'save_button');
    expect(find.textContaining('hours overlap'), findsOneWidget);
    expect(repository.hours, before);
  });

  testWidgets('says that the first hours close the other days', (tester) async {
    repository.hours = OpeningHoursDto();
    await pumpHours(tester, repository);
    expect(find.textContaining('leave out then count as'), findsOneWidget);
    await tap(tester, 'day_monday');
    await tap(tester, 'open_switch');
    await enter(tester, 'opens_0_field', '10');
    await enter(tester, 'closes_0_field', '22');
    await tap(tester, 'save_button');
    expect(repository.hours.weekly.keys, [Weekday.monday]);
    expect(find.text('Closed'), findsNWidgets(6));
  });

  testWidgets('keeps what somebody else changed meanwhile', (tester) async {
    final cubit = await pumpHours(tester, repository);
    await tap(tester, 'day_tuesday');
    await tap(tester, 'open_switch');
    await enter(tester, 'opens_0_field', '10:00');
    await enter(tester, 'closes_0_field', '12:00');
    final others = [period('08:00', '09:00')];
    final now = OpeningHoursDto(weekly: {Weekday.monday: others});
    repository
      ..hours = now
      ..errors.add(offline);
    await cubit.load();
    await tap(tester, 'save_button');
    expect(find.textContaining('could not reach'), findsNWidgets(2));
    expect(repository.hours, now);
    await cubit.load();
    await tap(tester, 'save_button');
    expect(repository.hours.weekly, {
      Weekday.monday: others,
      Weekday.tuesday: [period('10:00', '12:00')],
    });
  });

  testWidgets('closes the form when the server refuses the person', (
    tester,
  ) async {
    await pumpHours(tester, repository);
    await tap(tester, 'day_monday');
    repository.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await tap(tester, 'save_button');
    expect(control('dialog'), findsNothing);
  });

  testWidgets('offers to try again when the hours do not come', (tester) async {
    repository.errors.add(offline);
    await pumpHours(tester, repository);
    await tap(tester, 'retry_button');
    expect(find.text('10:00–22:00'), findsOneWidget);
  });

  testWidgets('looks right and is accessible, also in the form', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final (brightness, seed, size) in looks) {
      await pumpHours(
        tester,
        repository,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await expectAccessible(tester);
      await tap(tester, 'day_friday');
      await expectAccessible(tester);
      await tap(tester, 'cancel_button');
    }
    handle.dispose();
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpHours(tester, repository);
    expect(find.text('Delovni čas'), findsOneWidget);
    expect(find.text('Ponedeljek'), findsOneWidget);
  });
}
