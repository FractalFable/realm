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
      ],
      tables: [for (final name in '12'.split('')) sampleTable(name)],
    );
  });
  String? text(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data;
  bool canPay(WidgetTester tester) => tester
      .widgetList<RealmButton>(key('cash_button'))
      .every((button) => button.onPressed != null);

  Future<void> open(WidgetTester tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
  }

  testWidgets('takes everything after a question, and closes', (tester) async {
    await open(tester);
    await tap(tester, 'cash_button');
    expect(find.text('Take €31.80 in cash?'), findsOneWidget);
    await tap(tester, 'cancel_button');
    expect(repository.sent, isEmpty);
    await tap(tester, 'card_button');
    expect(find.text('Take €31.80 by card?'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(repository.sent.single.method, PaymentMethod.card);
    expect(key('due'), findsNothing);
    expect(find.text('Recorded: €31.80, Card.'), findsOneWidget);
  });

  testWidgets('takes a typed amount, but no wrong one', (tester) async {
    await open(tester);
    await tap(tester, 'part_amount');
    expect(canPay(tester), isFalse);
    for (final wrong in ['0', '31.81', 'x']) {
      await tester.enterText(key('amount_field'), wrong);
      await tester.pumpAndSettle();
      expect(find.text('Type an amount up to €31.80.'), findsOneWidget);
      expect(canPay(tester), isFalse);
    }
    await tester.enterText(key('amount_field'), '12,40');
    await tester.pumpAndSettle();
    expect(text(tester, 'to_take'), 'To take: €12.40');
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'due'), '€19.40');
    expect(text(tester, 'notice'), 'Recorded: €12.40, Cash.');
    expect(find.text('−€12.40'), findsOneWidget);
    expect(canPay(tester), isFalse); // The field is empty again.
  });

  testWidgets('splits equally until nothing is left', (tester) async {
    await open(tester);
    await tap(tester, 'part_split');
    await tap(tester, 'people_more');
    for (final share in ['€10.60', '€10.60', '€10.60']) {
      expect(text(tester, 'to_take'), 'To take: $share');
      await tap(tester, 'cash_button');
      await tap(tester, 'confirm_button');
    }
    expect(repository.recorded, hasLength(3));
    expect(repository.bills, isEmpty);
    expect(key('due'), findsNothing);
  });

  testWidgets('takes the price of the chosen items', (tester) async {
    await open(tester);
    await tap(tester, 'part_lines');
    expect(canPay(tester), isFalse);
    await tap(tester, 'pick_1_0_more');
    await tap(tester, 'pick_1_0_more');
    await tap(tester, 'pick_2_1_more');
    await tap(tester, 'pick_1_0_less');
    expect(find.text('House lager: 1 of 3'), findsOneWidget);
    expect(text(tester, 'to_take'), 'To take: €8.30');
    await tap(tester, 'card_button');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'due'), '€23.50');
    expect(find.text('House lager: 1 of 3'), findsNothing);
  });

  testWidgets('takes only what the question said when the bill changes', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'cash_button');
    repository
      ..bills = [
        sampleBill('1', orders: [sampleOrder(1)]),
      ]
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(find.text('Take €31.80 in cash?'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(repository.sent.single.amount, euros(3180));
    expect(repository.recorded, isEmpty);
    expect(text(tester, 'notice'), BillsStrings.en.changed);
    expect(text(tester, 'to_take'), 'To take: €15.90');
  });

  testWidgets('settles a payment without an answer before any other', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'part_split');
    repository.lostAnswers = 1;
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'unknown'), contains('€15.90, Cash'));
    expect(key('cash_button'), findsNothing);
    expect(key('part_split'), findsNothing);
    await tap(tester, 'close_button');
    expect(find.text(BillsStrings.en.unclear), findsOneWidget);
    await tap(tester, 'open_1');
    await tap(tester, 'pay_again_button');
    expect(repository.sent, hasLength(2));
    expect(repository.recorded, hasLength(1));
    expect(text(tester, 'due'), '€15.90');
    expect(text(tester, 'notice'), 'Recorded: €15.90, Cash.');
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    expect(repository.recorded, hasLength(2));
  });

  testWidgets('takes no share of a bill that is out of date', (tester) async {
    await open(tester);
    await tap(tester, 'part_split');
    await tap(tester, 'people_more');
    await tap(tester, 'cash_button');
    // The payment is recorded, but the fetch after it fails.
    repository.fetchErrors.add(failure(.networkError));
    await tap(tester, 'confirm_button');
    expect(repository.recorded.values.single.amount, euros(1060));
    expect(text(tester, 'to_take'), 'To take: –');
    expect(canPay(tester), isFalse);
    await tap(tester, 'refresh_button');
    expect(text(tester, 'to_take'), 'To take: €10.60');
    expect(canPay(tester), isTrue);
  });

  testWidgets('has nothing to pay when nothing is due', (tester) async {
    repository.bills = [
      sampleBill(
        '1',
        orders: [sampleOrder(1)],
        payments: [PaymentDto(method: .cash, amount: euros(1590))],
      ),
    ];
    await open(tester);
    expect(text(tester, 'due'), '€0.00');
    expect(key('cash_button'), findsNothing);
    expect(key('part_all'), findsNothing);
  });

  testWidgets('works everywhere', (tester) async {
    for (final part in ['amount', 'split', 'lines']) {
      await checkEverywhere(tester, repository, () async {
        await tap(tester, 'open_1');
        await tap(tester, 'part_$part');
        // Back to the top, or half a chip counts as too small.
        await tester.ensureVisible(key('due'));
        await tester.pumpAndSettle();
      });
    }
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'open_1');
      await tap(tester, 'cash_button');
    });
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'open_1');
      // Each run has a new cubit, so it loses the answer again.
      repository.errors.add(failure(.networkError));
      await tap(tester, 'cash_button');
      await tap(tester, 'confirm_button');
      expect(key('pay_again_button'), findsOneWidget);
    });
  });
}
