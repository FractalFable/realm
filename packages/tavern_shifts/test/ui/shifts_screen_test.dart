import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_shifts/src/ui/shifts_strings.dart';
import 'package:tavern_shifts/tavern_shifts.dart';

import '../sample_shifts.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_shifts_$name'));

void main() {
  late FakeShiftRepository repository;
  setUp(() => repository = sampleRepository());

  Future<void> pump(
    WidgetTester tester, {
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
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: ShiftsScreen(ownId: 'ana', clock: () => today),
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

  testWidgets('shows who works when, and whose shift is whose', (tester) async {
    await pump(tester);
    expect(find.text('Dec 28 – Jan 3, 2027'), findsOneWidget);
    expect(find.text('Wednesday, Dec 30 · Today'), findsOneWidget);
    expect(find.text('Ana (you)'), findsOneWidget);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('16:00–00:00'), findsOneWidget);
    expect(find.text('Nobody'), findsNWidgets(5));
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
      semantics.dispose();
    });
  }
}
