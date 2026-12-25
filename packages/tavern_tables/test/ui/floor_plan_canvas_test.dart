import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_tables/src/cubit/floor_plan_cubit.dart';
import 'package:tavern_tables/src/ui/floor_plan_canvas.dart';

import '../sample_tables.dart';

const _table = ValueKey('tavern_tables_spot_t1');

void main() {
  final one = sampleTable('1', spot: const TableSpot(x: 1, y: 1));
  final two = sampleTable(
    '2',
    spot: const TableSpot(x: 3, y: 3, width: 4, shape: .round),
  );
  late FloorPlanCubit cubit;
  setUp(() => cubit = FloorPlanCubit([one, two]));
  tearDown(() => cubit.close());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: ListView(children: const [FloorPlanCanvas()]),
          ),
        ),
      ),
    );
  }

  testWidgets('a finger drags a table on a phone, cell by cell', (
    tester,
  ) async {
    await pump(tester);
    // 24 pixels are a cell. Neither the page nor the plan may scroll instead.
    await tester.drag(find.byKey(_table), const Offset(50, 100));
    await tester.pump();
    expect(cubit.state.placed[one], const TableSpot(x: 3, y: 5));
    expect(cubit.state.selected, one);
  });

  testWidgets('a table can go there and back within one frame', (tester) async {
    await pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_table)),
    );
    await finger.moveBy(const Offset(24, 0));
    expect(cubit.state.placed[one], const TableSpot(x: 2, y: 1));
    await finger.moveBy(const Offset(-24, 0));
    await finger.up();
    expect(cubit.state.placed[one], const TableSpot(x: 1, y: 1));
    expect(cubit.state.changes, isEmpty);
  });

  testWidgets('scrolling with a trackpad moves no table', (tester) async {
    await pump(tester);
    await tester.trackpadFling(find.byKey(_table), const Offset(0, 100), 500);
    await tester.pumpAndSettle();
    expect(cubit.state.changes, isEmpty);
  });

  testWidgets('a table stops at the wall', (tester) async {
    await pump(tester);
    await tester.drag(find.byKey(_table), const Offset(-500, -500));
    expect(cubit.state.placed[one], const TableSpot(x: 0, y: 0));
  });

  testWidgets('the keyboard reaches a table while a screen reader is on', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.byKey(_table)),
      isSemantics(
        label: '1',
        isButton: true,
        isFocusable: true,
        hasFocusAction: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the arrow keys move the chosen table', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(_table));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(cubit.state.placed[one], const TableSpot(x: 2, y: 2));
  });

  testWidgets('the chosen table is on top, until a tap on the floor', (
    tester,
  ) async {
    await pump(tester);
    // Both tables cover this.
    final shared =
        tester.getTopLeft(find.byType(FloorPlanCanvas)) +
        const Offset(3.5 * 24, 3.5 * 24);
    await tester.tapAt(shared);
    await tester.pump();
    expect(cubit.state.selected, two);
    cubit.select(one);
    await tester.pumpAndSettle();
    await tester.tapAt(shared);
    expect(cubit.state.selected, one);
    await tester.tapAt(shared + const Offset(200, 200));
    expect(cubit.state.selected, isNull);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(320, 568)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      cubit.select(one);
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
