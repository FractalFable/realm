import 'dart:async';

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
  Future<void> open(WidgetTester tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'paid_button');
  }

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

  testWidgets('a paid bill opens again', (tester) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_9');
    await tap(tester, 'cash_button');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('No open bills'), findsOneWidget);
    final id = repository.paidBills.first.payments.single.id;
    await tap(tester, 'paid_button');
    await tap(tester, 'undo_$id');
    expect(find.textContaining('The bill opens again'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(
      text(tester, 'paid_notice'),
      'Undone: €15.90. The bill is open again.',
    );
    expect(key('undo_$id'), findsNothing);
    await tap(tester, 'paid_close_button');
    expect(key('open_9'), findsOneWidget);
  });

  testWidgets('says why a paid bill cannot open again', (tester) async {
    await open(tester);
    for (final (field, reason, words) in [
      ('table', 'taken', 'another open bill'),
      ('table', 'gone', 'no longer there'),
      ('receipt', 'pending', 'The till is making the receipt'),
      ('payment', 'refunded', 'already got money back'),
      ('payment', 'online', 'paid this online'),
    ]) {
      repository.errors.add(failure(.conflict, {field: reason}));
      await tap(tester, 'undo_3');
      await tap(tester, 'confirm_button');
      expect(text(tester, 'paid_notice'), contains(words));
    }
  });

  testWidgets('stays open until it is clear what became of an undo', (
    tester,
  ) async {
    await open(tester);
    final answer = Completer<void>();
    repository
      ..delay = answer.future
      ..errors.add(failure(.conflict, {'receipt': 'pending'}));
    await tester.tap(key('undo_3'));
    await tester.pumpAndSettle();
    await tester.tap(key('confirm_button'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(key('paid_close_button'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(key('paid_close_button'), findsOneWidget);
    answer.complete();
    await tester.pumpAndSettle();
    expect(text(tester, 'paid_notice'), contains('The till is making'));
    await tap(tester, 'paid_close_button');
    expect(key('paid_close_button'), findsNothing);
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
    expect(key('paid_button'), findsOneWidget);
  });

  testWidgets('shows older ones, and says when it cannot', (tester) async {
    repository.paidPageSize = 2;
    await open(tester);
    expect(find.textContaining('Table 1'), findsNothing);
    await tap(tester, 'paid_more_button');
    expect(find.textContaining('Table 1'), findsOneWidget);
    expect(key('paid_more_button'), findsNothing);
    repository.fetchErrors.add(failure(.networkError));
    await tap(tester, 'paid_refresh_button');
    expect(key('outdated'), findsOneWidget);
    repository.paidBills = [];
    await tap(tester, 'paid_refresh_button');
    expect(key('outdated'), findsNothing);
    expect(find.text('No bill is paid yet.'), findsOneWidget);
  });

  testWidgets('looks right and is accessible everywhere', (tester) async {
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'paid_button');
    });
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
