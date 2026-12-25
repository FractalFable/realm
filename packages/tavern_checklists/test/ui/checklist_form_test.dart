import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_core/tavern_core.dart';

import '../sample.dart';

void main() {
  late FakeChecklistRepository repository;
  setUp(() => repository = FakeChecklistRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(800, 1200),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = ChecklistsCubit(
      repository,
      onRefused: () {},
      clock: () => DateTime(2026, 6, 17, 16, 30),
    );
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          home: const Scaffold(body: ChecklistsScreen(isAdmin: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey('tavern_checklists_$name'));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, Map<String, String> texts) async {
    for (final MapEntry(key: field, value: text) in texts.entries) {
      await tester.enterText(key('${field}_field'), text);
    }
    await tester.pumpAndSettle();
  }

  Future<void> repeat(WidgetTester tester, String label) async {
    await tap(tester, 'repeat_field');
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  const filled = {
    'name': ' Cleaning ',
    'tasks': 'Tables\n\n Floor',
    'starts': '17',
    'ends': '1.30',
  };

  testWidgets('an admin writes a list that repeats', (tester) async {
    await pump(tester);
    expect(find.textContaining('Add the first one'), findsOneWidget);
    await tap(tester, 'add_button');
    await type(tester, filled);
    expect(find.text('Ends the next day.'), findsOneWidget);
    await tap(tester, 'day_monday');
    await repeat(tester, 'Every 1 h 30 min');
    await tap(tester, 'save_button');
    expect(key('edit_dialog'), findsNothing);
    final saved = repository.checklists.single;
    expect(saved.name, 'Cleaning');
    expect(saved.tasks, ['Tables', 'Floor']);
    expect(
      saved.schedule,
      ChecklistSchedule(
        days: {...Weekday.values}..remove(Weekday.monday),
        hours: .parse(opens: '17:00', closes: '01:30'),
        everyMinutes: 90,
      ),
    );
    expect(find.text('Cleaning'), findsOneWidget);
  });

  testWidgets('says what is missing or wrong', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    for (final day in Weekday.values) {
      await tap(tester, 'day_${day.name}');
    }
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 60 characters.'), findsOneWidget);
    expect(find.textContaining('different tasks'), findsOneWidget);
    expect(find.text('Such as 16:00'), findsNWidgets(2));
    expect(find.text('Pick a day.'), findsOneWidget);

    await type(tester, {...filled, 'ends': '18:00'});
    await tap(tester, 'day_monday');
    await repeat(tester, 'Every 1 h');
    await tap(tester, 'save_button');
    expect(find.textContaining('longer than'), findsOneWidget);
    expect(repository.checklists, isEmpty);
    await repeat(tester, 'Once');
    await tap(tester, 'save_button');
    expect(repository.checklists.single.schedule.everyMinutes, isNull);
  });

  testWidgets('keeps what is typed when saving fails', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await type(tester, filled);
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Taken.',
        fieldErrors: const {'name': 'taken'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('with this name'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(repository.checklists, hasLength(1));
  });

  testWidgets('an admin changes a list, and keeps an odd interval', (
    tester,
  ) async {
    repository.checklists.add(sample('Opening', every: 25));
    await pump(tester);
    await tap(tester, 'menu_Opening');
    await tap(tester, 'edit');
    expect(find.text('Every 25 min'), findsOneWidget);
    await type(tester, {'tasks': 'Lights\nDoors'});
    await tap(tester, 'save_button');
    final saved = repository.checklists.single;
    expect(saved.id, 'id of Opening');
    expect(saved.tasks, ['Lights', 'Doors']);
    expect(saved.schedule, sample('Opening', every: 25).schedule);
  });

  for (final brightness in Brightness.values) {
    for (final (seed, size) in const [
      (0xFF6B2D5C, Size(390, 844)),
      (0xFF00695C, Size(1280, 800)),
    ]) {
      testWidgets('the form is easy to use in $brightness at $size', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pump(tester, brightness: brightness, seed: seed, size: size);
        await tap(tester, 'add_button');
        await tap(tester, 'save_button');
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
