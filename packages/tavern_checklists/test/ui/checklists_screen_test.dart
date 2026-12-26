import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_checklists/tavern_checklists.dart';

import '../sample.dart';

void main() {
  late FakeChecklistRepository repository;
  late DateTime now;
  setUp(() {
    now = DateTime(2026, 6, 17, 16, 30);
    final closing = sample('Closing', starts: '23:00', ends: '02:00');
    repository = FakeChecklistRepository(
      clock: () => now,
      checklists: [
        sample('Opening'),
        sample('Cleaning', starts: '12:00', ends: '22:00', every: 120),
        closing,
        sample('Deep clean', days: {.monday}),
      ],
    );
  });

  Future<ChecklistsCubit> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 1400),
    bool isAdmin = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = ChecklistsCubit(
      repository,
      onRefused: () {},
      clock: () => now,
    );
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: ChecklistsScreen(isAdmin: isAdmin),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Finder key(String name) => find.byKey(ValueKey('tavern_checklists_$name'));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  bool isTicked(WidgetTester tester, String name) =>
      tester.widget<CheckboxListTile>(key(name)).value!;
  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('shows what is late, due, and later', (tester) async {
    await pump(tester);
    expect(find.text('Late, was due by 02:00 · 0 of 2'), findsOneWidget);
    expect(find.text('By 17:00 · 0 of 2'), findsOneWidget);
    expect(find.text('By 18:00 · 0 of 2'), findsOneWidget);
    expect(find.text('From Mon 16:00'), findsOneWidget);
    final tops = [
      for (final name in [
        ...['Closing', 'Opening', 'Cleaning', 'Later', 'Deep clean'],
      ])
        top(tester, name),
    ];
    expect(tops, [...tops]..sort());
  });

  testWidgets('staff tick a list off, and take one tick back', (tester) async {
    await pump(tester);
    await tap(tester, 'task_Opening_Lights');
    expect(isTicked(tester, 'task_Opening_Lights'), isTrue);
    expect(find.text('Ana · 16:30'), findsOneWidget);
    expect(find.text('By 17:00 · 1 of 2'), findsOneWidget);
    expect(find.text('Done'), findsNothing);

    await tap(tester, 'task_Opening_Till');
    expect(top(tester, 'Opening'), greaterThan(top(tester, 'Done')));
    expect(key('task_Opening_Till'), findsNothing);
    await tap(tester, 'open_Opening');
    await tap(tester, 'task_Opening_Till');
    expect(top(tester, 'Opening'), lessThan(top(tester, 'Cleaning')));
    expect(repository.ticks.single.task, 'Lights');
  });

  testWidgets('shows a tick at once, and says when it failed', (tester) async {
    await pump(tester);
    final answer = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = answer.future;
    await tester.tap(key('task_Opening_Lights'));
    await tester.pump();
    expect(isTicked(tester, 'task_Opening_Lights'), isTrue);
    answer.complete();
    await tester.pumpAndSettle();
    expect(isTicked(tester, 'task_Opening_Lights'), isFalse);
    expect(find.textContaining('could not reach'), findsOneWidget);

    repository.errors.add(ApiError(code: .conflict, message: 'Changed.'));
    await tap(tester, 'task_Opening_Lights');
    expect(find.textContaining('has changed'), findsOneWidget);
  });

  testWidgets('has something to say without lists, or a server', (
    tester,
  ) async {
    repository.checklists.clear();
    repository.errors.add(offline);
    final cubit = await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.textContaining('no checklists yet'), findsOneWidget);
    repository
      ..checklists.add(sample('Deep clean', days: {.monday}))
      ..errors.add(offline);
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('out of date'), findsOneWidget);
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Nothing to do right now.'), findsOneWidget);
  });

  testWidgets('looks back at who did what', (tester) async {
    final opening = repository.checklists.first;
    now = DateTime(2026, 6, 18, 12);
    repository.ticks.add(done(opening, 'Lights'));
    await pump(tester, size: const Size(390, 2400));
    await tap(tester, 'history_button');
    final history = key('history_dialog');
    Finder shown(String text) =>
        find.descendant(of: history, matching: find.text(text));
    expect(shown('Wed 17. 6.'), findsOneWidget);
    expect(shown('Ana · 16:05'), findsOneWidget);
    expect(shown('Not done'), findsWidgets);
    repository.errors.add(offline);
    await tap(tester, 'previous_day_button');
    expect(shown('Tue 16. 6.'), findsOneWidget);
    await tap(tester, 'retry_day_button');
    expect(shown('Ana · 16:05'), findsNothing);
    for (final guideline in [
      textContrastGuideline,
      androidTapTargetGuideline,
    ]) {
      await expectLater(tester, meetsGuideline(guideline));
    }
    await tap(tester, 'close_history_button');
    expect(history, findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Zamuja, rok je bil 02:00 · 0 od 2'), findsOneWidget);
    expect(find.text('Od pon. 16:00'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final (seed, size) in const [
      (0xFF6B2D5C, Size(390, 844)),
      (0xFF00695C, Size(1280, 800)),
    ]) {
      testWidgets('is easy to use in $brightness at $size', (tester) async {
        final handle = tester.ensureSemantics();
        repository.ticks.add(done(repository.checklists.first, 'Lights'));
        await pump(
          tester,
          brightness: brightness,
          seed: seed,
          size: size,
          isAdmin: true,
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        handle.dispose();
      });
    }
  }

  for (final size in const [Size(320, 568), Size(844, 390)]) {
    testWidgets('earlier days fit in large text at $size', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, size: size);
      await tap(tester, 'history_button'); // Fails if it overflows.
      final next = key('next_day_button');
      expect(next.hitTestable(), findsOneWidget);
      final row = find.ancestor(of: next, matching: find.byType(Row)).first;
      final date = find.descendant(of: row, matching: find.byType(Text));
      expect(
        tester.getRect(date).right,
        lessThanOrEqualTo(tester.getRect(next).left),
      );
    });
  }
}
