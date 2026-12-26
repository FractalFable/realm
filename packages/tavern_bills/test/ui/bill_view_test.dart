import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_bills/src/ui/bills_strings.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';
import 'pump_bills.dart';

void main() {
  late FakeBillRepository repository;
  setUp(() {
    repository = FakeBillRepository(
      bills: [
        sampleBill('1', orders: [sampleOrder(1), sampleOrder(2)]),
        sampleBill('2', orders: [sampleOrder(3)]),
      ],
      tables: [for (final name in '123'.split('')) sampleTable(name)],
    );
  });

  /// The tables that have an open bill.
  String tables() =>
      repository.bills.map((bill) => bill.table.table.name).join(' ');

  testWidgets('moves a bill, and says where it joins another one', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'move_button');
    expect(key('move_to_1'), findsNothing);
    expect(find.text(BillsStrings.en.joins), findsOneWidget); // Only table 2.
    await tap(tester, 'cancel_button');
    expect(tables(), '1 2');
    await tap(tester, 'move_button');
    await tap(tester, 'move_to_3');
    expect(tables(), '3 2');
    expect(key('due'), findsNothing);
    expect(
      find.text('Table 1, Terrace is now at Table 3, Terrace.'),
      findsOneWidget,
    );
    await tap(tester, 'open_3');
    await tap(tester, 'move_button');
    await tap(tester, 'move_to_2');
    expect(tables(), '2');
    expect(repository.bills.single.orders, hasLength(3));
  });

  testWidgets('names what the guest picked', (tester) async {
    final OrderDto(:id, :number, :table, :status, :placedAt, :lines, :total) =
        sampleOrder(1);
    final order = OrderDto(
      id: id,
      number: number,
      table: table,
      status: status,
      placedAt: placedAt,
      lines: [
        OrderLineDto(
          name: lines.first.name,
          quantity: lines.first.quantity,
          unitPrice: lines.first.unitPrice,
          options: [
            LocalizedText(const {'en': 'With lime'}),
            LocalizedText(const {'en': 'No foam'}),
          ],
        ),
        lines.last,
      ],
      note: null,
      total: total,
    );
    repository = FakeBillRepository(
      bills: [
        sampleBill('1', orders: [order]),
      ],
      tables: [sampleTable('1')],
    );
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    expect(find.text('3 × House lager\nWith lime, No foam'), findsOneWidget);
    expect(find.text('1 × Soup'), findsOneWidget);
  });

  testWidgets('a takeaway bill is paid, but not moved', (tester) async {
    repository.bills = [
      ...repository.bills,
      sampleBill('Eva', orders: [sampleOrder(4)], isTakeaway: true),
    ];
    await pumpBills(tester, repository);
    expect(find.text('Takeaway: Eva'), findsOneWidget);
    await tap(tester, 'open_Eva');
    expect(tester.widget<Text>(key('due')).data, '€15.90');
    expect(key('move_button'), findsNothing);
    expect(key('move_order_4'), findsNothing);
    await tap(tester, 'close_button');
    await tap(tester, 'open_1');
    expect(key('move_button'), findsOneWidget);
    expect(key('move_order_1'), findsOneWidget);
  });

  testWidgets('moves one order, and closes after the last one', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'move_order_1');
    await tap(tester, 'move_to_2');
    expect(tester.widget<Text>(key('due')).data, '€15.90');
    expect(find.text('Order 1 is now at Table 2, Terrace.'), findsOneWidget);
    await tap(tester, 'move_order_2');
    await tap(tester, 'move_to_3');
    expect(tables(), '2 3');
    expect(key('due'), findsNothing);
    expect(find.text('Order 2 is now at Table 3, Terrace.'), findsOneWidget);
  });

  testWidgets('says why something could not move', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    Future<void> expectNotice(String control, String text) async {
      await tap(tester, control);
      await tap(tester, 'move_to_2');
      expect(tester.widget<Text>(key('notice')).data, text);
    }

    const paid = {'payments': 'paid'};
    repository.errors.add(failure(.conflict, paid));
    await expectNotice('move_button', BillsStrings.en.bothPaid);
    repository.errors.add(failure(.conflict, paid));
    await expectNotice('move_order_1', BillsStrings.en.orderPaid);
    repository.errors.add(failure(.conflict, const {'bill': 'currency'}));
    await expectNotice('move_button', BillsStrings.en.currency);
    repository.errors.add(failure(.conflict));
    await expectNotice('move_button', BillsStrings.en.changed);
    repository.errors.add(failure(.networkError));
    await expectNotice('move_button', BillsStrings.en.unreachable);
    expect(tables(), '1 2');
  });

  testWidgets('says it where one can see it, also on a long bill', (
    tester,
  ) async {
    repository.bills = [
      sampleBill('1', orders: [for (var i = 1; i < 12; i++) sampleOrder(i)]),
    ];
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    repository.errors.add(failure(.networkError));
    await tap(tester, 'move_button');
    await tap(tester, 'move_to_2');
    expect(key('notice').hitTestable(), findsOneWidget);
    expect(key('due').hitTestable(), findsNothing); // It is scrolled away.
  });

  testWidgets('does not move an order that has left meanwhile', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'move_order_1');
    await repository.moveOrder('o1', 't3');
    repository.sayChanged();
    await tester.pumpAndSettle();
    await tap(tester, 'move_to_2');
    expect(tester.widget<Text>(key('notice')).data, BillsStrings.en.changed);
    expect(tables(), '1 2 3');
    repository.errors.add(failure(.notFound));
    await tap(tester, 'move_order_2');
    await tap(tester, 'move_to_2');
    expect(tester.widget<Text>(key('notice')).data, BillsStrings.en.changed);
  });

  testWidgets('closes also what it asks when the bill is gone', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'move_button');
    repository
      ..bills = []
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(key('move_to_3'), findsNothing);
    expect(key('due'), findsNothing);
    expect(find.text(BillsStrings.en.gone), findsOneWidget);
  });

  /// How many of each line the orders at the first table have.
  List<List<int>> counts() => [
    for (final order in repository.bills.first.orders)
      [for (final line in order.lines) line.quantity],
  ];
  String? notice(WidgetTester tester) =>
      tester.widget<Text>(key('notice')).data;

  testWidgets('removes some of an item, and says so', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'remove_1_0');
    expect(find.text('Remove (€3.80)'), findsOneWidget);
    await tap(tester, 'remove_count_more');
    expect(find.text('House lager: 2 of 3'), findsOneWidget);
    expect(find.textContaining('will be cancelled'), findsNothing);
    await tap(tester, 'cancel_button');
    expect(counts().first, [3, 1]);

    await tap(tester, 'remove_1_0');
    await tap(tester, 'remove_count_more');
    await tap(tester, 'confirm_button');
    expect(counts(), [
      [1, 1],
      [3, 1],
    ]);
    expect(notice(tester), 'Removed: 2 × House lager');
    expect(tester.widget<Text>(key('due')).data, '€24.20');
    expect(find.text('1 × House lager'), findsOneWidget);
    // The notice, and what stays below the order.
    expect(find.text('Removed: 2 × House lager'), findsNWidgets(2));
  });

  testWidgets('says which of two variants it removes', (tester) async {
    final OrderDto(:id, :number, :table, :status, :placedAt, :lines) =
        sampleOrder(1);
    repository.bills = [
      sampleBill(
        '1',
        orders: [
          OrderDto(
            id: id,
            number: number,
            table: table,
            status: status,
            placedAt: placedAt,
            lines: [
              for (final (position, option) in ['Mint', 'Ginger'].indexed)
                OrderLineDto(
                  name: lines.first.name,
                  quantity: 1,
                  unitPrice: euros(380),
                  options: [
                    LocalizedText({'en': option}),
                  ],
                  position: position,
                ),
            ],
            note: null,
            total: euros(760),
          ),
        ],
      ),
    ];
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    expect(
      tester.widget<RealmIconButton>(key('remove_1_0')).tooltip,
      'Remove: House lager, Mint',
    );
    await tap(tester, 'remove_1_1');
    expect(find.text('Remove House lager, Ginger?'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(notice(tester), 'Removed: 1 × House lager\nGinger');
  });

  testWidgets('says that the last item cancels the order', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_2');
    await tap(tester, 'remove_3_1');
    expect(key('remove_count_more'), findsNothing); // There is only one.
    await tap(tester, 'confirm_button');
    await tap(tester, 'remove_3_0');
    await tap(tester, 'remove_count_more');
    expect(find.textContaining('will be cancelled'), findsNothing);
    await tap(tester, 'remove_count_more');
    expect(find.textContaining('will be cancelled'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(tables(), '1');
    expect(key('due'), findsNothing);
    expect(find.text('Removed: 3 × House lager'), findsOneWidget);
  });

  testWidgets('warns if somebody may be making it', (tester) async {
    repository.bills = [
      sampleBill('1', orders: [sampleOrder(1, status: .accepted)]),
      sampleBill('2', orders: [sampleOrder(2, status: .ready)]),
    ];
    await pumpBills(tester, repository);
    for (final (table, warns) in [('1', true), ('2', false)]) {
      await tap(tester, 'open_$table');
      await tap(tester, 'remove_${table}_0');
      expect(
        find.textContaining(BillsStrings.en.removeInMaking),
        warns ? findsOneWidget : findsNothing,
      );
      await tap(tester, 'cancel_button');
      await tap(tester, 'close_button');
    }
  });

  testWidgets('says why something could not be removed', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    for (final (error, text) in [
      (
        failure(.conflict, const {'payments': 'paid'}),
        BillsStrings.en.removePaid,
      ),
      (failure(.conflict, const {'bill': 'closed'}), BillsStrings.en.gone),
      (failure(.conflict, const {'items': 'changed'}), BillsStrings.en.changed),
      (failure(.notFound), BillsStrings.en.changed),
      (failure(.networkError), BillsStrings.en.unreachable),
    ]) {
      repository.errors.add(error);
      await tap(tester, 'remove_1_0');
      await tap(tester, 'confirm_button');
      expect(notice(tester), text);
    }
    expect(counts().first, [3, 1]);
  });

  testWidgets('removes what the waiter saw, or nothing', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'remove_1_0');
    // A colleague corrects the same mistake, while this dialog is open.
    await repository.removeItem(
      RemoveOrderItemRequest(orderId: 'o1', position: 0, quantity: 2, seen: 3),
    );
    repository.sayChanged();
    await tester.pumpAndSettle();
    await tap(tester, 'confirm_button');
    expect(notice(tester), BillsStrings.en.changed);
    expect(counts().first, [1, 1]);

    // Its answer gets lost, but the bill says what happened.
    repository.lostAnswers = 1;
    await tap(tester, 'remove_1_1');
    await tap(tester, 'confirm_button');
    expect(notice(tester), BillsStrings.en.unreachable);
    expect(counts().first, [1]);
    expect(find.text('Removed: 1 × Soup'), findsOneWidget);
  });

  testWidgets('removes nothing while the waiter picks what to pay', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await tap(tester, 'part_lines');
    expect(key('remove_1_0'), findsNothing);
    await tap(tester, 'part_all');
    expect(key('remove_1_0'), findsOneWidget);
  });

  testWidgets('asks what to remove everywhere', (tester) async {
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'open_1');
      await tap(tester, 'remove_1_0');
    });
  });

  testWidgets('asks for a table everywhere', (tester) async {
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'open_1');
      await tap(tester, 'move_button');
    });
  });
}
