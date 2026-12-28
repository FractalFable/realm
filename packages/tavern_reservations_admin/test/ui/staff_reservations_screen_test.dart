import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';

import '../sample.dart';
import 'pump.dart';

void main() {
  late FakeStaffReservationRepository repository;
  setUp(
    () => repository = FakeStaffReservationRepository(
      now: now,
      reservations: [
        sample('Ana', note: 'By the window'),
        sample(
          'Bor',
          status: .accepted,
          tableId: 't1',
          email: 'bor@example.com',
          message: const .new(channel: .email, state: .failed),
        ),
        sample('Cene', after: const Duration(days: 1)),
        sample('Dora', status: .cancelled, after: const Duration(days: 3)),
      ],
      tables: tables,
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 1400),
  }) async {
    final cubit = StaffReservationsCubit(repository, onRefused: () {});
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await pumpVenue(
      tester,
      BlocProvider.value(value: cubit, child: const StaffReservationsScreen()),
      brightness: brightness,
      seed: seed,
      size: size,
    );
  }

  ReservationStatus status(int index) => repository.reservations[index].status;

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('staff accept a wish, and the guests come', (tester) async {
    await pump(tester);
    expect(top(tester, 'To answer'), lessThan(top(tester, 'By the window')));
    expect(find.text('Today · 20:00 · 4 people · Ana'), findsOneWidget);
    expect(find.text('Tomorrow · 18:00 · 4 people · Cene'), findsOneWidget);
    expect(top(tester, 'By the window'), lessThan(top(tester, 'Today')));
    expect(find.text('Confirmed · Table 1 · Terrace'), findsOneWidget);
    expect(top(tester, 'Today'), lessThan(top(tester, 'Mon 22 June')));
    expect(find.text('Cancelled by the guest'), findsOneWidget);

    await tap(tester, 'accept_id of Ana');
    expect(find.text('Also reserved: 20:00 Bor'), findsOneWidget);
    await tap(tester, 'table_t2');
    await tap(tester, 'save_button');
    expect(find.text('Confirmed · Table 2'), findsOneWidget);
    await tap(tester, 'arrived_id of Ana');
    expect(find.text('Here · Table 2'), findsOneWidget);
    await tap(tester, 'back_id of Ana');
    await tap(tester, 'table_id of Ana');
    await tap(tester, 'table_none');
    await tap(tester, 'save_button');
    expect(find.text('Confirmed · No table yet'), findsOneWidget);
  });

  testWidgets('staff decline, and can take it back', (tester) async {
    await pump(tester);
    await tap(tester, 'decline_id of Ana');
    await tap(tester, 'back_button');
    expect(status(0), ReservationStatus.requested);
    await tap(tester, 'decline_id of Ana');
    await tap(tester, 'decline_yes');
    expect(status(0), ReservationStatus.declined);
    await tap(tester, 'accept_id of Ana');
    await tap(tester, 'save_button');
    expect(status(0), ReservationStatus.accepted);
  });

  testWidgets('staff see whether the guest was told', (tester) async {
    Finder told(String name) =>
        find.byKey(ValueKey('tavern_reservations_admin_told_id of $name'));
    repository.reservations.clear();
    repository.reservations.add(sample('Ana', email: 'ana@example.com'));
    await pump(tester);
    expect(find.text('ana@example.com'), findsOneWidget);
    expect(told('Ana'), findsNothing);
    repository.nextMessage = const .new(channel: .email, state: .waiting);
    await tap(tester, 'accept_id of Ana');
    await tap(tester, 'save_button');
    expect(find.textContaining('email to the guest is on'), findsOneWidget);
    for (final (channel, state, text)
        in <(MessageChannel, MessageState, String)>[
          (.email, .sent, 'Email sent'),
          (.email, .failed, 'email to the guest may not have arrived'),
          (.sms, .waiting, 'text message to the guest is on'),
          (.sms, .sent, 'Text message sent'),
          (.sms, .failed, 'text message to the guest may not have arrived'),
        ]) {
      repository.reservations[0] = sample(
        'Ana',
        status: .accepted,
        message: .new(channel: channel, state: state),
      );
      final screen = tester.element(find.byType(StaffReservationsScreen));
      await screen.read<StaffReservationsCubit>().refresh();
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
    }
    await tap(tester, 'arrived_id of Ana');
    expect(told('Ana'), findsNothing);
  });

  testWidgets('an answer counts also if its card is out of sight by then', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 600));
    await tap(tester, 'accept_id of Ana');
    for (var i = 0; i < 20; i++) {
      repository.reservations.add(
        sample('Guest $i', after: const Duration(minutes: 1)),
      );
    }
    final screen = tester.element(find.byType(StaffReservationsScreen));
    await screen.read<StaffReservationsCubit>().refresh();
    await tester.pumpAndSettle();
    expect(find.text('Today · 20:00 · 4 people · Ana'), findsNothing);
    await tap(tester, 'save_button');
    expect(status(0), ReservationStatus.accepted);
  });

  testWidgets('does not undo what a colleague did meanwhile', (tester) async {
    await pump(tester);
    await tap(tester, 'accept_id of Ana');
    repository.reservations[0] = sample('Ana', status: .declined);
    final screen = tester.element(find.byType(StaffReservationsScreen));
    await screen.read<StaffReservationsCubit>().refresh();
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(status(0), ReservationStatus.declined);
    expect(find.textContaining('Ana: Something has changed'), findsOneWidget);
  });

  testWidgets('nothing happens if somebody has signed out by then', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'accept_id of Ana');
    final screen = tester.element(find.byType(StaffReservationsScreen));
    unawaited(screen.read<StaffReservationsCubit>().close());
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(status(0), ReservationStatus.requested);
  });

  testWidgets('a table that is gone counts as none', (tester) async {
    repository.reservations.add(
      sample('Eva', status: .accepted, tableId: 'gone'),
    );
    await pump(tester);
    expect(find.text('Confirmed · No table yet'), findsOneWidget);
    await tap(tester, 'arrived_id of Eva');
    expect(repository.reservations.last.status, ReservationStatus.arrived);
    expect(repository.reservations.last.tableId, isNull);
  });

  testWidgets('says when an answer did not arrive', (tester) async {
    await pump(tester);
    repository.errors.addAll([offline, offline]);
    await tap(tester, 'arrived_id of Bor');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(find.textContaining('out of date'), findsOneWidget);
  });

  testWidgets('has something to say without guests, or a server', (
    tester,
  ) async {
    repository.reservations.clear();
    repository.errors.add(offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.textContaining('Nobody has reserved'), findsOneWidget);
  });

  testWidgets('has room for large Slovenian text on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher
      ..localeTestValue = const Locale('sl')
      ..textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pump(tester, size: const Size(320, 568)); // Fails if it overflows.
    await tap(tester, 'accept_id of Ana');
    expect(find.text('Katera miza?'), findsOneWidget);
  });

  for (final (brightness, seed, size) in looks) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
