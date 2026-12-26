import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations_admin/src/ui/answer_dialogs.dart';
import 'package:tavern_reservations_admin/src/ui/staff_reservations_strings.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';

import '../sample.dart';
import 'pump.dart';

void main() {
  final bor = sample(
    'Bor',
    status: .accepted,
    tableId: 't1',
    after: const Duration(hours: 1),
  );

  late List<Object?> answers;
  setUp(() => answers = []);

  Future<void> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) ask, {
    (Brightness, int, Size) look = (.light, 0xFF6B2D5C, const Size(390, 844)),
  }) async {
    final (brightness, seed, size) = look;
    await pumpVenue(
      tester,
      Builder(
        builder: (context) => RealmButton.quiet(
          onPressed: () async => answers.add(await ask(context)),
          child: const Text('Ask'),
        ),
      ),
      brightness: brightness,
      seed: seed,
      size: size,
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
  }

  late FakeStaffReservationRepository repository;
  late StaffReservationsCubit cubit;
  setUp(() {
    repository = FakeStaffReservationRepository(
      now: now,
      reservations: [bor],
      tables: [...tables],
    );
    cubit = StaffReservationsCubit(repository, onRefused: () {});
    addTearDown(() => unawaited(cubit.close()));
  });

  Future<Object?> Function(BuildContext) which(ReservationDto reservation) =>
      (context) => chooseTable(
        context,
        reservation,
        StaffReservationsReady(
          ReservationListDto(
            now: now,
            reservations: [bor, reservation],
            tables: tables,
          ),
        ),
        cubit,
      );

  testWidgets('says who has a table around the same time', (tester) async {
    final ana = sample('Ana', note: 'By the window');
    await open(tester, which(ana));
    expect(find.text('Ana · Today · 20:00 · 4 people'), findsOneWidget);
    expect(find.text('By the window'), findsOneWidget);
    expect(find.text('Also reserved: 19:00 Bor'), findsOneWidget);
    await tap(tester, 'table_t2');
    await tap(tester, 'save_button');
    expect(answers, [(tableId: 't2')]);
  });

  testWidgets('hears what happens to the tables meanwhile', (tester) async {
    await open(tester, which(sample('Ana')));
    await tap(tester, 'table_t2');
    repository.reservations.add(
      sample('Cene', status: .accepted, tableId: 't2'),
    );
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Also reserved: 20:00 Cene'), findsOneWidget);
    repository.tables.removeLast();
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Table 2'), findsNothing);
    await tap(tester, 'save_button');
    expect(answers, [(tableId: null)]);
  });

  testWidgets('a guest can come without a table, or keep one', (tester) async {
    await open(tester, which(sample('Ana')));
    await tap(tester, 'save_button');
    await open(tester, which(sample('Ana', status: .accepted, tableId: 't2')));
    expect(find.text('Save'), findsOneWidget);
    await tap(tester, 'save_button');
    await open(tester, which(sample('Ana', status: .accepted, tableId: 'old')));
    await tap(tester, 'save_button');
    await open(tester, which(sample('Ana')));
    await tap(tester, 'back_button');
    expect(answers, [
      (tableId: null),
      (tableId: 't2'),
      (tableId: null), // That table is gone.
      null,
    ]);
  });

  testWidgets('asks before it declines', (tester) async {
    Future<bool> ask(BuildContext context) =>
        confirmDecline(context, bor, now: now);
    await open(tester, ask);
    expect(find.textContaining('Bor · Today · 19:00'), findsOneWidget);
    await tap(tester, 'back_button');
    await open(tester, ask);
    await tap(tester, 'decline_yes');
    expect(answers, [false, true]);
  });

  test('names days and people in both languages', () {
    const en = StaffReservationsStrings.en;
    const sl = StaffReservationsStrings.sl;
    String day(StaffReservationsStrings strings, int days) =>
        strings.day(now.add(Duration(days: days)), now: now);
    expect(day(en, 0), 'Today');
    // 01:00 on the next day is less than a day away.
    expect(sl.day(now.add(const Duration(hours: 7)), now: now), 'Jutri');
    expect(day(en, 3), 'Mon 22 June');
    expect(day(sl, -1), 'čet. 18. 6.');
    expect(
      [
        for (final count in [1, 2, 4, 5, 11]) sl.people(count),
      ],
      ['1 oseba', '2 osebi', '4 osebe', '5 oseb', '11 oseb'],
    );
  });

  for (final look in looks) {
    testWidgets('is accessible, ${look.$1.name} at ${look.$3}', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, which(sample('Ana')), look: look);
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
