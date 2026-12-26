import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_floor/tavern_floor.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final _noon = DateTime(2030, 1, 1, 12);

BillTableDto _table(String name, {String? zone = 'Bar', TableSpot? spot}) =>
    BillTableDto(
      id: 't$name',
      table: GuestTableDto(name: name, zone: zone),
      spot: spot,
    );

BillDto _bill(BillTableDto table) => BillDto(
  id: 'b${table.id}',
  table: table,
  openedAt: _noon,
  orders: const [],
  payments: const [],
  total: Money(minorUnits: 760, currencyCode: 'EUR'),
  due: Money(minorUnits: 760, currencyCode: 'EUR'),
);

TableCallDto _call(
  BillTableDto table, {
  TableCallKind kind = .waiter,
  int minute = 5,
}) => TableCallDto(
  id: '${table.id} ${kind.name}',
  kind: kind,
  table: table.table,
  calledAt: _noon.add(Duration(minutes: minute)),
);

/// What the venue's own clock shows.
final _evening = DateTime.utc(2030, 1, 1, 18);

ReservationDto _reservation(BillTableDto? table, {required int inMinutes}) =>
    ReservationDto(
      id: 'r${table?.id} $inMinutes',
      at: _evening.add(Duration(minutes: inMinutes)),
      guests: 4,
      name: 'Ana Example',
      phone: '+15550100123',
      note: null,
      status: .accepted,
      tableId: table?.id,
    );

/// At the far corner, at the near one, and not on the plan. The last one has
/// the name of the first, in another zone.
final _one = _table(
  '1',
  spot: const TableSpot(x: 1, y: 1, width: 2, height: 2),
);
final _two = _table('2', spot: const TableSpot(x: 20, y: 12, shape: .round));
final _three = _table('3');
const _garden = BillTableDto(
  id: 'garden',
  table: GuestTableDto(name: '1', zone: 'Garden'),
  spot: TableSpot(x: 5, y: 5),
);
final _tables = [_one, _two, _three, _garden];

Finder _key(String name) => find.byKey(ValueKey('tavern_floor_$name'));

Finder _in(String name, Finder finder) =>
    find.descendant(of: _key(name), matching: finder);

void main() {
  late List<BillDto> opened;
  late List<TableCallDto> finished;
  late int retries;
  late bool canFinish;
  setUp(() {
    opened = [];
    finished = [];
    retries = 0;
    canFinish = true;
  });

  Future<void> pump(
    WidgetTester tester, {
    List<BillTableDto>? tables,
    List<BillDto> bills = const [],
    List<TableCallDto>? calls = const [],
    bool hasOpen = true,
    bool isLive = true,
    bool hasFailed = false,
    Set<String> finishing = const {},
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 700),
    double textScale = 1,
    List<ReservationDto>? reservations,
    Widget Function(BillTableDto table)? tableAction,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: RealmPage(
            child: FloorScreen(
              open: hasOpen
                  ? OpenBillsDto(bills: bills, tables: tables ?? _tables)
                  : null,
              calls: calls,
              expected: reservations == null
                  ? null
                  : (now: _evening, reservations: reservations),
              tableAction: tableAction,
              isLive: isLive,
              hasFailed: hasFailed,
              finishing: finishing,
              onRetry: () => retries++,
              onOpenBill: opened.add,
              onFinishCall: (call) async {
                finished.add(call);
                return canFinish;
              },
            ),
          ),
        ),
      ),
    );
    // A spinner never settles.
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('shows which tables have a bill, call, or neither', (
    tester,
  ) async {
    await pump(tester, bills: [_bill(_one), _bill(_two)], calls: [_call(_two)]);
    expect(
      _in('table_t1', find.byIcon(RealmIcons.receiptFilled)),
      findsOneWidget,
    );
    // The call is more urgent than the bill.
    expect(
      _in('table_t2', find.byIcon(RealmIcons.callBellFilled)),
      findsOneWidget,
    );
    expect(
      _in('table_t2', find.byIcon(RealmIcons.receiptFilled)),
      findsNothing,
    );
    expect(_in('table_t3', find.byType(Icon)), findsNothing);
    expect(find.text('Not on the floor plan'), findsOneWidget);
    expect(_key('table_garden'), findsNothing);
    expect(
      find.bySemanticsLabel('Table 2, Bar. Calls the waiter. Open bill'),
      findsOneWidget,
    );
  });

  testWidgets('has room for what the app can do at a table', (tester) async {
    await pump(
      tester,
      size: const Size(320, 480),
      textScale: 2,
      bills: [_bill(_two)],
      tableAction: (table) => Text('Do it at ${table.table.name}'),
    );
    expect(find.textContaining('Do it at'), findsNothing);
    await tap(tester, 'table_t2');
    await tester.ensureVisible(find.text('Do it at 2'));
    await tester.pumpAndSettle();
    expect(find.text('Do it at 2').hitTestable(), findsOneWidget);
  });

  testWidgets('shows who has reserved a table, and which are taken soon', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(find.text('Reserved soon'), findsNothing);
    await pump(
      tester,
      bills: [_bill(_three)],
      reservations: [
        _reservation(_one, inMinutes: 119),
        _reservation(_three, inMinutes: 30),
        _reservation(_two, inMinutes: 120),
        _reservation(null, inMinutes: 60),
      ],
    );
    expect(find.text('Reserved soon'), findsOneWidget); // The legend.
    expect(
      _in('table_t1', find.byIcon(RealmIcons.armchairFilled)),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('1, Bar.*Reserved soon')), findsOne);
    // A bill says more about now, and there is time until the last one.
    expect(
      _in('table_t3', find.byIcon(RealmIcons.receiptFilled)),
      findsOneWidget,
    );
    expect(
      _in('table_t2', find.byIcon(RealmIcons.armchairFilled)),
      findsNothing,
    );
    await tap(tester, 'table_t2');
    expect(
      _in('panel', find.text('Reserved for 20:00: Ana Example, 4 people')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('says when guests come tomorrow', (tester) async {
    await pump(
      tester,
      reservations: [
        _reservation(_one, inMinutes: -30),
        _reservation(_one, inMinutes: 5 * 60),
        _reservation(_one, inMinutes: 18 * 60),
      ],
    );
    await tap(tester, 'table_t1');
    for (final text in ['17:30', '23:00', 'tomorrow, 12:00']) {
      expect(
        find.text('Reserved for $text: Ana Example, 4 people'),
        findsOneWidget,
      );
    }
  });

  testWidgets('opens the bill of a table', (tester) async {
    await pump(tester, bills: [_bill(_two)]);
    await tap(tester, 'table_t2');
    expect(find.text('Left to pay: €7.60'), findsOneWidget);
    await tap(tester, 'open_bill_button');
    expect(opened, [_bill(_two)]);

    await tap(tester, 'table_t1');
    expect(_in('panel', find.text('No open bill')), findsOneWidget);
    expect(_key('open_bill_button'), findsNothing);
    await tap(tester, 'close_button');
    expect(_key('panel'), findsNothing);
  });

  testWidgets('leads to a call in another zone, the oldest first', (
    tester,
  ) async {
    final calls = [_call(_garden), _call(_one, minute: 9)];
    await pump(tester, calls: calls);
    expect(
      tester.getTopLeft(_key('calling_garden')).dx,
      lessThan(tester.getTopLeft(_key('calling_t1')).dx),
    );
    await tap(tester, 'calling_garden');
    // Not the table with the same name in the first zone.
    expect(_key('table_garden'), findsOneWidget);
    expect(_key('table_t1'), findsNothing);
    expect(_in('panel', find.text('Table 1, Garden')), findsOneWidget);
    expect(find.text('Calls the waiter (since 12:05)'), findsOneWidget);
    await tap(tester, 'done_waiter');
    expect(finished, [calls.first]);
    expect(find.byKey(const ValueKey('realm_toast')), findsNothing);
  });

  testWidgets('says so if a call could not be finished', (tester) async {
    canFinish = false;
    await pump(tester, calls: [_call(_one, kind: .bill)]);
    await tap(tester, 'table_t1');
    await tap(tester, 'done_bill');
    expect(
      find.text('Table 1, Bar: We could not mark this as done. Try again.'),
      findsOneWidget,
    );
  });

  testWidgets('a call that is being finished cannot be finished again', (
    tester,
  ) async {
    final call = _call(_one);
    await pump(tester, calls: [call], finishing: {call.id});
    await tap(tester, 'table_t1');
    expect(tester.widget<RealmButton>(_key('done_waiter')).onPressed, isNull);
  });

  testWidgets('the chosen table follows changes until it is gone', (
    tester,
  ) async {
    await pump(tester, bills: [_bill(_one)], calls: [_call(_one)]);
    await tap(tester, 'table_t1');
    await pump(tester);
    expect(_in('panel', find.text('No open bill')), findsOneWidget);
    expect(_key('done_waiter'), findsNothing);
    await pump(tester, tables: [_garden]);
    expect(_key('panel'), findsNothing);
    expect(_key('table_garden'), findsOneWidget);
    expect(_key('zone_0'), findsNothing);
  });

  testWidgets('a zone shows its own tables', (tester) async {
    await pump(tester);
    await tap(tester, 'table_t1');
    await tap(tester, 'zone_1');
    expect(_key('table_garden'), findsOneWidget);
    expect(_key('table_t1'), findsNothing);
    expect(_key('panel'), findsNothing);
  });

  testWidgets('never shows tables without knowing who calls', (tester) async {
    await pump(tester, calls: null);
    expect(find.byType(RealmSpinner), findsOneWidget);
    await pump(tester, hasOpen: false, hasFailed: true);
    await tester.tap(_key('retry_button'));
    expect(retries, 1);
  });

  testWidgets('says when it can be out of date', (tester) async {
    await pump(tester);
    expect(_key('connection'), findsNothing);
    await pump(tester, isLive: false);
    expect(find.textContaining('No live connection'), findsOneWidget);
    await pump(tester, isLive: false, hasFailed: true);
    expect(find.textContaining('cannot reach the server'), findsOneWidget);
  });

  testWidgets('says so if there are no tables', (tester) async {
    await pump(tester, tables: const []);
    expect(find.textContaining('There are no tables yet'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester, bills: [_bill(_one)], calls: [_call(_one)]);
    await tap(tester, 'table_t1');
    expect(find.text('Miza 1, Bar'), findsWidgets);
    expect(find.text('Kliče natakarja (od 12:05)'), findsOneWidget);
    expect(find.textContaining('Še za plačilo: 7,60'), findsOneWidget);
  });

  testWidgets('shows a call from a table that the bills do not know yet', (
    tester,
  ) async {
    await pump(tester, calls: [_call(_table('99'))]);
    expect(find.text('Table 99, Bar'), findsOneWidget);
    await tap(tester, 'calling_99');
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone on its side scrolls to the chosen table', (
    tester,
  ) async {
    const screen = Size(700, 170);
    await pump(
      tester,
      bills: [_bill(_one)],
      calls: [_call(_one), _call(_garden)],
      size: screen,
    );
    await tap(tester, 'calling_garden');
    expect(tester.takeException(), isNull);
    expect(
      (Offset.zero & screen).overlaps(tester.getRect(_key('panel'))),
      isTrue,
    );
    await tap(tester, 'done_waiter');
    expect(finished, [_call(_garden)]);
  });

  testWidgets('large text fits on a small phone', (tester) async {
    await pump(
      tester,
      bills: [_bill(_one)],
      calls: [
        _call(_one),
        _call(_one, kind: .bill),
      ],
      size: const Size(320, 480),
      textScale: 2,
    );
    await tap(tester, 'calling_t1');
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final seed in const [0xFF6B2D5C, 0xFF00695C]) {
      for (final size in const [Size(390, 700), Size(1280, 800)]) {
        testWidgets('is accessible, ${brightness.name} $seed at $size', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await pump(
            tester,
            bills: [_bill(_one), _bill(_two)],
            calls: [_call(_two)],
            reservations: [
              _reservation(_two, inMinutes: 30),
              _reservation(_three, inMinutes: 30),
            ],
            brightness: brightness,
            seed: seed,
            size: size,
          );
          for (final choose in [false, true]) {
            if (choose) {
              await tap(tester, 'calling_t2');
            }
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
          }
          semantics.dispose();
        });
      }
    }
  }
}
