import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// The control called [name].
Finder control(String name) => find.byKey(ValueKey('tavern_hours_admin_$name'));

/// Shorthand for the hours of one period.
OpeningPeriod period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

/// A day in December 2026, closed unless it has [periods].
SpecialDayDto december(
  int day, {
  List<OpeningPeriod> periods = const [],
  Map<String, String>? note,
}) => SpecialDayDto(
  date: DateTime.utc(2026, 12, day),
  periods: periods,
  note: note == null ? null : LocalizedText(note),
);

/// Shows the screen on the evening of 20 December 2026.
Future<HoursAdminCubit> pumpHours(
  WidgetTester tester,
  HoursAdminRepository repository, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cubit = HoursAdminCubit(repository, onRefused: () {});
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
          child: HoursAdminScreen(clock: () => DateTime(2026, 12, 20, 20)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return cubit;
}

/// Taps the control called [name], also if it is further down.
Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(control(name));
  await tester.pumpAndSettle();
  await tester.tap(control(name));
  await tester.pumpAndSettle();
}

/// Types [text] into the control called [name].
Future<void> enter(WidgetTester tester, String name, String text) async {
  await tester.enterText(control(name), text);
  await tester.pumpAndSettle();
}

/// Checks contrast, sizes and labels of what is on the screen.
Future<void> expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

/// Looks and sizes to check.
const looks = [
  (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
  (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
];
