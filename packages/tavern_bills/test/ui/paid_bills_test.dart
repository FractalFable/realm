import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_bills/src/ui/bills_strings.dart';
import 'package:tavern_bills/tavern_bills.dart';

import '../sample.dart';
import 'pump_bills.dart';

void main() {
  late FakeBillRepository repository;
  setUp(() {
    repository =
        FakeBillRepository(
            bills: [
              sampleBill('9', orders: [sampleOrder(1)]),
            ],
            tables: [sampleTable('9')],
          )
          ..paidBills = [
            samplePaidBill('3'),
            samplePaidBill('2', hour: 11, method: .online, canUndo: false),
            samplePaidBill('1', hour: 10, method: .cash, canUndo: false),
          ];
  });
  String? text(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data;
  testWidgets('undoes a payment on an open bill after a question', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_9');
    await tap(tester, 'part_split');
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'due'), '€7.95');
    final id = repository.bills.single.payments.single.id;
    await tap(tester, 'undo_$id');
    expect(find.text('Undo €7.95, Cash?'), findsOneWidget);
    expect(find.textContaining('The bill opens again'), findsNothing);
    expect(find.textContaining('once the bill is paid'), findsOneWidget);
    await tap(tester, 'cancel_button');
    expect(text(tester, 'due'), '€7.95');

    repository.errors.add(failure(.conflict, {'payment': 'counted'}));
    await tap(tester, 'undo_$id');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'notice'), contains('is in a cash report'));

    await tap(tester, 'undo_$id');
    await tap(tester, 'confirm_button');
    expect(text(tester, 'notice'), 'Undone: €7.95.');
    expect(text(tester, 'due'), '€15.90');
    expect(key('undo_$id'), findsNothing);
  });

  testWidgets('a bill that is gone takes the question with it', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_9');
    await tap(tester, 'part_split');
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    final id = repository.bills.single.payments.single.id!;
    await tap(tester, 'undo_$id');
    repository
      ..bills = []
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(key('confirm_button'), findsNothing);
    expect(key('due'), findsNothing);
    expect(find.textContaining('no longer open'), findsOneWidget);
  });

  test('explains every refusal in both languages', () {
    for (final strings in BillsStrings.values) {
      final texts = {
        for (final reason in [
          {'payment': 'counted'},
          {'payment': 'refunded'},
          {'payment': 'online'},
          {'receipt': 'pending'},
          {'table': 'taken'},
          {'table': 'gone'},
          {'amount': 'left'},
          {'payment': 'unknown'},
        ])
          strings.explainReversal(failure(.conflict, reason)),
        strings.explainReversal(failure(.networkError)),
        strings.explainReversal(failure(.internalError)),
      };
      expect(texts, hasLength(10));
    }
  });
}
