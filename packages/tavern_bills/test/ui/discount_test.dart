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
      tables: [sampleTable('1')],
      bills: [
        sampleBill('1', orders: [sampleOrder(1)]),
      ],
    );
    addTearDown(repository.close);
  });

  String? textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data;
  bool canConfirm(WidgetTester tester) =>
      tester.widget<RealmButton>(key('confirm_button')).onPressed != null;
  Future<void> open(WidgetTester tester) async {
    await tap(tester, 'discount_button');
  }

  testWidgets('takes something off the whole bill, and back', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await open(tester);
    expect(key('no_discount_button'), findsNothing);
    expect(canConfirm(tester), isFalse);
    await tap(tester, 'percent_10');
    // 3 × 3.42 and 4.05.
    expect(textOf(tester, 'would_be'), 'The bill then comes to €14.31.');
    await tap(tester, 'confirm_button');
    expect(textOf(tester, 'notice'), 'Discount: 10 %');
    expect(textOf(tester, 'due'), '€14.31');
    expect(
      find.text('3 × House lager\ninstead of €11.40\nDiscount: 10 %'),
      findsOneWidget,
    );

    await open(tester);
    await tap(tester, 'no_discount_button');
    expect(textOf(tester, 'notice'), 'No discount');
    expect(textOf(tester, 'due'), '€15.90');
  });

  testWidgets('takes something off one item', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await open(tester);
    await tester.enterText(key('percent_field'), '101');
    await tester.pumpAndSettle();
    expect(find.text(BillsStrings.en.wrongPercent), findsOneWidget);
    expect(canConfirm(tester), isFalse);
    await tester.enterText(key('percent_field'), '30');
    await tester.pumpAndSettle();
    await tap(tester, 'discount_line_0');
    expect(textOf(tester, 'would_be'), 'The bill then comes to €14.55.');
    await tap(tester, 'discount_line_1');
    expect(canConfirm(tester), isFalse);
    await tap(tester, 'discount_line_1');
    await tap(tester, 'confirm_button');
    final [lager, soup] = repository.bills.single.orders.single.lines;
    expect((lager.percentOff, soup.percentOff), (null, 30));
  });

  testWidgets('never comes to less than what is paid', (tester) async {
    repository.bills = [
      sampleBill(
        '1',
        orders: [sampleOrder(1)],
        payments: [PaymentDto(method: .cash, amount: euros(1000))],
      ),
    ];
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await open(tester);
    await tap(tester, 'percent_50');
    expect(key('discount_paid'), findsOneWidget);
    expect(canConfirm(tester), isFalse);
    await tap(tester, 'percent_20');
    expect(canConfirm(tester), isTrue);
  });

  testWidgets('warns before a whole bill costs nothing', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await open(tester);
    await tap(tester, 'percent_100');
    expect(textOf(tester, 'would_be'), BillsStrings.en.discountAll);
    await tap(tester, 'discount_line_0');
    expect(textOf(tester, 'would_be'), 'The bill then comes to €11.40.');
  });

  testWidgets('says why it was not possible', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    for (final (error, text) in [
      (
        failure(.conflict, const {'payments': 'paid'}),
        BillsStrings.en.discountPaid,
      ),
      (failure(.conflict, const {'bill': 'closed'}), BillsStrings.en.gone),
      (failure(.conflict, const {'items': 'changed'}), BillsStrings.en.changed),
      (failure(.notFound), BillsStrings.en.changed),
      (failure(.networkError), BillsStrings.en.unreachable),
    ]) {
      repository.errors.add(error);
      await open(tester);
      await tap(tester, 'percent_10');
      await tap(tester, 'confirm_button');
      expect(textOf(tester, 'notice'), text);
    }
    expect(repository.bills.single.total, euros(1590));
  });

  testWidgets('sends what the waiter saw', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    await open(tester);
    await tap(tester, 'percent_10');
    // A guest orders more meanwhile.
    repository
      ..bills = [
        sampleBill('1', orders: [sampleOrder(1), sampleOrder(2)]),
      ]
      ..sayChanged();
    await tester.pumpAndSettle();
    await tap(tester, 'confirm_button');
    expect(textOf(tester, 'notice'), BillsStrings.en.changed);
    expect(repository.bills.single.total, euros(3180));
  });

  testWidgets('an older server cannot do it', (tester) async {
    final OrderDto(:id, :number, :table, :placedAt, :total) = sampleOrder(1);
    repository.bills = [
      sampleBill(
        '1',
        orders: [
          OrderDto(
            id: id,
            number: number,
            table: table,
            status: .served,
            placedAt: placedAt,
            lines: [
              OrderLineDto(
                name: LocalizedText(const {'en': 'Lager'}),
                quantity: 1,
                unitPrice: total,
              ),
            ],
            note: null,
            total: total,
          ),
        ],
      ),
    ];
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    expect(key('move_button'), findsOneWidget);
    expect(key('discount_button'), findsNothing);
  });

  testWidgets('is accessible', (tester) async {
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'open_1');
      await open(tester);
      await tap(tester, 'percent_100');
    });
  });
}
