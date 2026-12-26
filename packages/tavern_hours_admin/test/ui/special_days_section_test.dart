import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_hours_admin/src/ui/special_days_section.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'pump_hours.dart';

const _holiday = {'en': 'Holiday', 'sl': 'Dopust'};

void main() {
  final past = december(1);
  final short = december(
    24,
    periods: [period('10:00', '14:00')],
    note: const {'en': 'Christmas Eve', 'de': 'Heiligabend'},
  );
  final holiday = [
    for (var day = 25; day < 29; day++) december(day, note: _holiday),
  ];
  late FakeHoursAdminRepository repository;
  setUp(
    () => repository = FakeHoursAdminRepository(
      OpeningHoursDto(specialDays: [past, short, ...holiday]),
    ),
  );

  test('groups equal days in a row, from today on', () {
    List<int> lengths(int today, List<SpecialDayDto> days) => [
      for (final group in groupSpecialDays(
        days,
        today: DateTime.utc(2026, 12, today),
      ))
        group.length,
    ];
    expect(lengths(20, [past, short, ...holiday]), [1, 4]);
    expect(lengths(27, [past, short, ...holiday]), [2]);
    expect(lengths(1, [december(3), december(5)]), [1, 1]);
  });

  testWidgets('shows what is coming, a long holiday in one row', (
    tester,
  ) async {
    await pumpHours(tester, repository);
    expect(find.text('Thursday, Dec 24, 2026'), findsOneWidget);
    expect(find.text('10:00–14:00\nChristmas Eve'), findsOneWidget);
    expect(find.text('Dec 25, 2026 – Dec 28, 2026'), findsOneWidget);
    expect(find.text('Closed\nHoliday'), findsOneWidget);
    expect(find.textContaining('Dec 1, 2026'), findsNothing);
  });

  testWidgets('adds a day, and explains when it is taken', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'add_button');
    await tap(tester, 'first_day_button');
    await tester.tap(find.text('30'));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.text('Last day: Wednesday, Dec 30, 2026'), findsOneWidget);
    await tap(tester, 'last_day_button');
    await tester.tap(find.text('31'));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await enter(tester, 'note_sl_field', ' Dopust ');
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Taken.',
        fieldErrors: const {'date': 'Taken.'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('already a special day'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(control('dialog'), findsNothing);
    expect(repository.hours.specialDays, [
      past,
      short,
      ...holiday,
      for (final day in [30, 31]) december(day, note: const {'sl': 'Dopust'}),
    ]);
  });

  testWidgets('changes a holiday as a whole', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'special_2026-12-25');
    await tap(tester, 'last_day_button');
    await tester.tap(find.text('26'));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tap(tester, 'open_switch');
    await enter(tester, 'opens_0_field', '18:00');
    await enter(tester, 'closes_0_field', '19:00');
    await tap(tester, 'save_button');
    expect(repository.hours.specialDays, [
      past,
      short,
      for (final day in [25, 26])
        december(day, periods: [period('18:00', '19:00')], note: _holiday),
    ]);
  });

  testWidgets('can change a day that is many years away', (tester) async {
    final far = SpecialDayDto(date: DateTime.utc(2050, 6, 5));
    repository.hours = OpeningHoursDto(specialDays: [far]);
    await pumpHours(tester, repository);
    await tap(tester, 'special_2050-06-05');
    await tap(tester, 'first_day_button');
    await tester.tap(find.text('4'));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(repository.hours.specialDays.single.date, DateTime.utc(2050, 6, 4));
  });

  testWidgets('keeps a note in a language that no form has', (tester) async {
    repository.hours = OpeningHoursDto(
      specialDays: [
        december(24, note: const {'en': 'Christmas Eve', 'fr': 'Réveillon'}),
      ],
    );
    await pumpHours(tester, repository);
    await tap(tester, 'special_2026-12-24');
    await enter(tester, 'note_en_field', '');
    await tap(tester, 'save_button');
    expect(repository.hours.specialDays.single.note?.translations, {
      'fr': 'Réveillon',
    });
  });

  testWidgets('takes a note in more languages', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'special_2026-12-25');
    // Another day has German already.
    expect(find.text('Reason in German (optional)'), findsOneWidget);
    expect(control('note_it_field'), findsNothing);
    await tap(tester, 'add_it');
    await enter(tester, 'note_it_field', 'a' * 1000);
    await tap(tester, 'save_button');
    expect(find.textContaining('Use one line'), findsOneWidget);
    await enter(tester, 'note_it_field', 'Natale');
    await tap(tester, 'save_button');
    expect(control('dialog'), findsNothing);
    expect(
      repository.hours.specialDays[2].note,
      LocalizedText(const {..._holiday, 'it': 'Natale'}),
    );
  });

  testWidgets('can empty a note', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'special_2026-12-24');
    await enter(tester, 'note_en_field', '');
    await tap(tester, 'save_button');
    expect(repository.hours.specialDays[1].note?.translations, {
      'de': 'Heiligabend',
    });
  });

  testWidgets('refuses a long note, and hours that overlap', (tester) async {
    final before = repository.hours;
    await pumpHours(tester, repository);
    await tap(tester, 'special_2026-12-25');
    await enter(tester, 'note_en_field', 'a' * 1000);
    await tap(tester, 'save_button');
    expect(find.textContaining('Use one line'), findsOneWidget);
    await enter(tester, 'note_en_field', '');
    await tap(tester, 'open_switch');
    await enter(tester, 'opens_0_field', '10:00');
    await enter(tester, 'closes_0_field', '12:00');
    await tap(tester, 'add_period_button');
    await enter(tester, 'opens_1_field', '20:00');
    await enter(tester, 'closes_1_field', '11:00');
    await tap(tester, 'save_button');
    expect(find.textContaining('hours overlap'), findsOneWidget);
    expect(repository.hours, before);
  });

  testWidgets('deletes a holiday, once the person is sure', (tester) async {
    await pumpHours(tester, repository);
    await tap(tester, 'delete_2026-12-25');
    await tap(tester, 'cancel_button');
    expect(repository.hours.specialDays, hasLength(6));
    await tap(tester, 'delete_2026-12-25');
    await tap(tester, 'save_button');
    expect(repository.hours.specialDays, [past, short]);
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
      await tester.ensureVisible(control('add_button'));
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      await tap(tester, 'special_2026-12-25');
      await expectAccessible(tester);
      await tap(tester, 'cancel_button');
    }
    handle.dispose();
  });
}
