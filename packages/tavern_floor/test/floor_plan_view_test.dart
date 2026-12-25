import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_floor/src/floor_table.dart';
import 'package:tavern_floor/src/ui/floor_legend.dart';
import 'package:tavern_floor/src/ui/floor_plan_view.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final _noon = DateTime(2030, 1, 1, 12);

const _bar = BillTableDto(
  id: 'bar',
  table: GuestTableDto(name: '1', zone: 'Bar'),
  spot: TableSpot(x: 10, y: 6, width: 2, height: 2),
);
const _garden = BillTableDto(
  id: 'garden',
  table: GuestTableDto(name: '1', zone: 'Garden'),
  spot: TableSpot(x: 17, y: 12, shape: .round),
);

final _open = OpenBillsDto(
  tables: const [_bar, _garden],
  bills: [
    BillDto(
      id: 'b1',
      table: _garden,
      openedAt: _noon,
      orders: const [],
      payments: const [],
      total: Money(minorUnits: 760, currencyCode: 'EUR'),
      due: Money(minorUnits: 760, currencyCode: 'EUR'),
    ),
  ],
);

final _call = TableCallDto(
  id: 'c1',
  kind: .waiter,
  table: _bar.table,
  calledAt: _noon,
);

Finder _tile(String id) => find.byKey(ValueKey('tavern_floor_table_$id'));

void main() {
  test('a call belongs to the table with its name in its zone', () {
    final [bar, garden] = FloorTable.all(_open, [_call]);
    expect(bar.calls, [_call]);
    expect(bar.bill, isNull);
    expect(garden.calls, isEmpty);
    expect(garden.bill?.id, 'b1');
  });

  testWidgets('the keyboard reaches a table while a screen reader is on', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 60,
            child: TableTile(
              table: FloorTable.all(_open, [_call]).first,
              isSelected: true,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(_tile('bar')),
      isSemantics(
        label: 'Table 1, Bar. Calls the waiter. No open bill',
        identifier: 'tavern_floor_table_bar',
        isButton: true,
        isSelected: true,
        isFocusable: true,
        hasFocusAction: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel(RegExp('Table 1')));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets(
    'a small table shows its whole name in large text, and its focus',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            child: Center(
              child: SizedBox.square(
                dimension: 48,
                child: TableTile(
                  table: FloorTable.all(_open, [_call]).first,
                  isSelected: false,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final tile = tester.getRect(_tile('bar'));
      final name = tester.getRect(find.text('1'));
      final icon = tester.getRect(find.byType(Icon));
      expect(name.top, greaterThanOrEqualTo(tile.top));
      expect(name.bottom, lessThanOrEqualTo(icon.top + 0.01));
      expect(icon.bottom, lessThanOrEqualTo(tile.bottom));
      // Nothing opaque is between the ink and the color of the table.
      final ink = Material.of(tester.element(find.text('1')));
      expect(ink.color, isNotNull);
    },
  );

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(320, 568)),
    (Brightness.dark, 0xFF00695C, Size(1280, 800)),
  ]) {
    testWidgets('draws what a finger can hit, ${brightness.name} at $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final chosen = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          home: Scaffold(
            body: ListView(
              children: [
                FloorPlanView(
                  tables: FloorTable.all(_open, [_call]),
                  selectedId: 'garden',
                  height: 300,
                  onSelect: (table) => chosen.add(table.id),
                ),
                const FloorLegend(),
              ],
            ),
          ),
        ),
      );
      // The empty part of the plan is left out, so both are in sight.
      final bar = tester.getRect(_tile('bar'));
      final garden = tester.getRect(_tile('garden'));
      expect(bar.shortestSide, greaterThanOrEqualTo(48));
      expect(bar.left, moreOrLessEquals(bar.width / 2));
      expect(garden.right, lessThan(size.width));
      expect(garden.top, greaterThan(bar.bottom));
      await tester.tap(_tile('bar'));
      expect(chosen, ['bar']);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
