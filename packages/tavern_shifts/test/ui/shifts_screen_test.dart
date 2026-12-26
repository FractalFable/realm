import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_shifts/src/ui/shifts_strings.dart';
import 'package:tavern_shifts/tavern_shifts.dart';

import '../sample_shifts.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_shifts_$name'));

void main() {
  late FakeShiftRepository repository;
  setUp(() => repository = sampleRepository());

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = ShiftsCubit(repository, today: today, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: ShiftsScreen(
              ownId: 'ana',
              isAdmin: isAdmin,
              clock: () => today,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String field, String text) async {
    await tap(tester, field);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('staff see the week and cannot change it', (tester) async {
    await pump(tester, isAdmin: false);
    expect(find.text('Dec 28 – Jan 3, 2027'), findsOneWidget);
    expect(find.text('Wednesday, Dec 30 · Today'), findsOneWidget);
    expect(find.text('Ana (you)'), findsOneWidget);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('16:00–00:00'), findsOneWidget);
    expect(find.text('Nobody'), findsNWidgets(5));
    for (final id in ['add_button', 'types_button', 'menu_s1', 'add_1']) {
      expect(_key(id), findsNothing);
    }
    expect(find.text('Hours this week'), findsNothing);
  });

  testWidgets('shows what the app adds to a day and to the week', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = ShiftsCubit(repository, today: today, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: ShiftsScreen(
              ownId: 'ana',
              isAdmin: true,
              clock: () => today,
              dayNote: (day, name) => Text('Note ${day.day} for $name'),
              footer: const Text('Footer'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Note 28 for Monday, Dec 28'), findsOneWidget);
    expect(find.textContaining('Note '), findsNWidgets(7));
    expect(find.text('Footer'), findsOneWidget);
  });

  testWidgets('goes to other weeks and back', (tester) async {
    await pump(tester);
    expect(_key('this_week_button'), findsNothing);
    await tap(tester, 'next_button');
    expect(find.text('Jan 4 – Jan 10, 2027'), findsOneWidget);
    expect(find.byKey(const ValueKey('shift later')), findsOneWidget);
    expect(find.textContaining('Today'), findsNothing);
    await tap(tester, 'this_week_button');
    await tap(tester, 'previous_button');
    expect(find.text('Dec 21 – Dec 27, 2026'), findsOneWidget);
  });

  testWidgets('adds a shift of a kind, and stays open on an error', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'add_button');
    expect(find.text('Wednesday, Dec 30'), findsOneWidget); // Today.
    await tap(tester, 'save_button');
    expect(find.text('Pick someone.'), findsOneWidget);
    expect(find.text('Such as 16:00'), findsNWidgets(2));
    final behind = find.text('Cene').evaluate().length;
    await tap(tester, 'person_field');
    // The list does not offer someone who left.
    expect(find.text('Cene'), findsNWidgets(behind));
    await tester.tap(find.text('Bor').last);
    await tester.pumpAndSettle();
    await tap(tester, 'use_eve');
    expect(find.text('7 h 30 min, ends the next day'), findsOneWidget);
    repository.errors.add(overlap);
    await tap(tester, 'save_button');
    expect(find.textContaining('already works at that time'), findsOneWidget);
    await pick(tester, 'day_field', 'Thursday, Dec 31');
    await tap(tester, 'save_button');
    expect(_key('edit_dialog'), findsNothing);
    final added = repository.shifts.last;
    expect(
      (added.accountId, added.day, added.name, added.hours),
      ('bor', DateTime.utc(2026, 12, 31), 'Evening', hours('18:00', '01:30')),
    );
  });

  testWidgets('nobody can type while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await pick(tester, 'person_field', 'Bor');
    await tap(tester, 'use_eve');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      expect(field.focusNode.canRequestFocus, isFalse);
    }
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('edit_dialog'), findsNothing);
  });

  testWidgets('changes a shift with typed times', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_s1');
    await tap(tester, 'edit');
    await tester.enterText(_key('starts_field'), '9.30');
    await tester.enterText(_key('ends_field'), '17');
    await tester.enterText(_key('name_field'), ' ');
    await tap(tester, 'save_button');
    final changed = repository.shifts.first;
    expect(changed.id, 's1');
    expect((changed.name, changed.hours), (null, hours('09:30', '17:00')));
  });

  testWidgets('keeps someone who left on their old shift', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_s3');
    await tap(tester, 'edit');
    repository.errors.add(
      ApiError(
        code: .notFound,
        message: 'Left.',
        fieldErrors: const {'accountId': 'notFound'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('no longer works here'), findsOneWidget);
    await pick(tester, 'person_field', 'Admin without a name');
    await tap(tester, 'save_button');
    expect(repository.shifts[2].accountId, 'boss');
  });

  testWidgets('asks before it deletes, and adds up the hours', (tester) async {
    await pump(tester);
    final total = find.byKey(const ValueKey('total ana'));
    expect(find.descendant(of: total, matching: find.text('8 h')), findsOne);
    await tap(tester, 'menu_s1');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(repository.shifts, hasLength(4));
    await tap(tester, 'menu_s1');
    await tap(tester, 'delete');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'menu_s1');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.shifts.map((s) => s.id), isNot(contains('s1')));
    expect(total, findsNothing);
  });

  testWidgets('adds, changes and deletes kinds of shift', (tester) async {
    await pump(tester);
    await tap(tester, 'types_button');
    await tap(tester, 'add_type_button');
    await tester.enterText(_key('starts_field'), '800');
    await tester.enterText(_key('ends_field'), '16:00');
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 40 characters.'), findsOneWidget);
    await tester.enterText(_key('name_field'), 'Early');
    await tap(tester, 'save_button');
    expect(find.text('08:00–16:00'), findsWidgets);
    expect(repository.types.last.hours, hours('08:00', '16:00'));
    await tap(tester, 'type_menu_eve');
    await tap(tester, 'edit');
    await tester.enterText(_key('name_field'), 'Late');
    await tap(tester, 'save_button');
    expect(repository.types.first.name, 'Late');
    await tap(tester, 'type_menu_eve');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.types.single.name, 'Early');
    await tap(tester, 'close_types_button');
    expect(_key('types_dialog'), findsNothing);
  });

  testWidgets('leaves the kinds of shift when they are unknown', (
    tester,
  ) async {
    // The change arrives, but the fetch after it does not.
    final broken = _FailsAfterChange(repository.types);
    repository = broken;
    for (final change in ['add', 'delete']) {
      broken.isBroken = false;
      await pump(tester);
      await tap(tester, 'types_button');
      broken.isBroken = true;
      if (change == 'add') {
        await tap(tester, 'add_type_button');
        await tester.enterText(_key('name_field'), 'Early');
        await tester.enterText(_key('starts_field'), '8');
        await tester.enterText(_key('ends_field'), '16');
        await tap(tester, 'save_button');
      } else {
        await tap(tester, 'type_menu_eve');
        await tap(tester, 'delete');
        await tap(tester, 'confirm_button');
      }
      expect(_key('types_dialog'), findsNothing, reason: change);
      expect(_key('retry_button'), findsOneWidget, reason: change);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('leaves the kinds of shift when no longer an admin', (
    tester,
  ) async {
    final refusal = ApiError(code: .forbidden, message: 'No.');
    await pump(tester);
    for (final button in ['save_button', 'confirm_button']) {
      await tap(tester, 'types_button');
      await tap(tester, 'type_menu_eve');
      await tap(tester, button == 'save_button' ? 'edit' : 'delete');
      repository.errors.add(refusal);
      await tap(tester, button);
      expect(_key('types_dialog'), findsNothing, reason: button);
    }
    // The form for a shift closes too.
    await tap(tester, 'menu_s1');
    await tap(tester, 'edit');
    repository.errors.add(refusal);
    await tap(tester, 'save_button');
    expect(_key('edit_dialog'), findsNothing);
  });

  testWidgets('can retry, and speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.errors.add(offline);
    await pump(tester);
    expect(find.text('28. 12. – 3. 1. 2027'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('Sreda, 30. 12. · Danes'), findsOneWidget);
    expect(find.text('Ana (vi)'), findsOneWidget);
  });

  test('reads the times that people type', () {
    for (final (text, minutes) in [
      ('16:00', 960),
      (' 16.30 ', 990),
      ('1630', 990),
      ('830', 510),
      ('8', 480),
      ('0:00', 0),
      ('24:00', null),
      ('16:60', null),
      ('16:3', null),
      ('', null),
      ('noon', null),
    ]) {
      expect(parseTypedTime(text), minutes, reason: text);
    }
  });

  test('explains every refusal of the server', () {
    ApiError error(ApiErrorCode code, [String? field]) =>
        ApiError(code: code, message: 'No.', fieldErrors: {?field: 'x'});
    for (final strings in ShiftsStrings.values) {
      expect(strings.explain(error(.conflict, 'hours')), strings.overlap);
      expect(strings.explain(error(.conflict, 'name')), strings.taken);
      expect(strings.explain(error(.notFound, 'accountId')), strings.left);
      expect(strings.explain(error(.notFound)), strings.gone);
      expect(strings.explain(error(.internalError)), strings.failed);
    }
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, 'next_button');
      await check(); // Has one more button.
      await tap(tester, 'this_week_button');
      await tap(tester, 'types_button');
      await check();
      await tap(tester, 'close_types_button');
      await tap(tester, 'menu_s2');
      await check();
      await tap(tester, 'edit');
      await tester.enterText(_key('starts_field'), '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }
}

/// Loses the connection as soon as [isBroken] is set, but after a change.
final class _FailsAfterChange extends FakeShiftRepository {
  _FailsAfterChange(List<ShiftTypeDto> types) : super(types: types);

  bool isBroken = false;

  @override
  Future<ApiResult<ScheduleDto>> fetch(DateTime firstDay) async =>
      isBroken ? Err(offline) : await super.fetch(firstDay);
}
