import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';

/// The control called [name].
Finder control(String name) =>
    find.byKey(ValueKey('tavern_events_admin_$name'));

/// Shows the screen on the evening of 30 December 2026.
Future<EventsAdminCubit> pumpEvents(
  WidgetTester tester,
  EventAdminRepository repository, {
  PhotoPicker? picker,
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cubit = EventsAdminCubit(repository, onRefused: () {});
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
          child: EventsAdminScreen(
            picker: picker ?? FakePhotoPicker(),
            clock: () => DateTime(2026, 12, 30, 20),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return cubit;
}

/// Scrolls to the control called [name], also if the list has not built it yet.
Future<void> scrollTo(WidgetTester tester, String name) async {
  if (control(name).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      control(name),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(control(name));
  await tester.pumpAndSettle();
}

/// Taps the control called [name], also if it is further down.
Future<void> tap(WidgetTester tester, String name) async {
  await scrollTo(tester, name);
  await tester.tap(control(name));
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
