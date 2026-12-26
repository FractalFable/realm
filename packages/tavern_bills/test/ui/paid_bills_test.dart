import 'dart:async';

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
  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.enterText(key(name), text);
    await tester.pumpAndSettle();
  }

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

  testWidgets('offers only what is possible', (tester) async {
    await open(tester);
    expect(key('undo_3'), findsOneWidget);
    for (final id in [1, 2]) {
      expect(key('undo_$id'), findsNothing);
      expect(key('refund_$id'), findsOneWidget);
    }
    await tap(tester, 'refund_1');
    expect(key('refund_cash'), findsNothing); // There is no other way.
    expect(find.textContaining('yourself'), findsOneWidget);
    // The till never hears of it by itself.
    expect(find.textContaining('correct it there'), findsOneWidget);
    await tap(tester, 'refund_cancel_button');
    await tap(tester, 'refund_2');
    expect(find.textContaining('own portal'), findsOneWidget);
    await tap(tester, 'refund_cash');
    expect(find.textContaining('own portal'), findsNothing);
  });

  testWidgets('records a part, and then the rest', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tap(tester, 'refund_3');
    await tap(tester, 'refund_save_button');
    expect(find.textContaining('Enter one line'), findsOneWidget);
    await type(tester, 'refund_reason_field', ' Cold soup ');
    for (final wrong in ['', '0', '15,91', 'x']) {
      await type(tester, 'refund_amount_field', wrong);
      expect(find.text('Type an amount up to €15.90.'), findsOneWidget);
      await tap(tester, 'refund_save_button');
    }
    expect(repository.refunds, isEmpty);
    await type(tester, 'refund_amount_field', '4,50');
    await tap(tester, 'refund_cash');
    await tap(tester, 'refund_save_button');
    // Screen readers get it on its own, not as a part of the heading.
    expect(find.semantics.byLabel('Refund recorded: €4.50, Cash.'), findsOne);
    semantics.dispose();
    final sent = repository.refunds.single;
    expect((sent.paymentId, sent.reason), (3, 'Cold soup'));
    expect((sent.method, sent.amount), (PaymentMethod.cash, euros(450)));
    expect(text(tester, 'paid_notice'), 'Refund recorded: €4.50, Cash.');
    expect(text(tester, 'refunded_3'), 'Given back: €4.50');
    expect(key('undo_3'), findsNothing);

    await tap(tester, 'refund_3');
    await type(tester, 'refund_reason_field', 'Late');
    await tap(tester, 'refund_save_button');
    expect(repository.refunds.last.amount, euros(1140));
    expect(key('refund_3'), findsNothing); // Nothing is left.
  });

  testWidgets('a refund without an answer never counts twice', (tester) async {
    await open(tester);
    await tap(tester, 'refund_3');
    await type(tester, 'refund_amount_field', '5');
    await type(tester, 'refund_reason_field', 'Cold soup');
    repository.lostAnswers = 1;
    await tap(tester, 'refund_save_button');
    expect(text(tester, 'refund_problem'), contains('never counts twice'));
    expect(
      tester.widget<RealmTextField>(key('refund_amount_field')).enabled,
      false,
    );

    // Also after closing everything.
    await tap(tester, 'refund_cancel_button');
    await tap(tester, 'paid_close_button');
    await tap(tester, 'paid_button');
    await tap(tester, 'refund_3');
    expect(text(tester, 'refund_problem'), contains('never counts twice'));
    await tap(tester, 'refund_save_button');
    expect(repository.refunds.first, same(repository.refunds.last));
    expect(repository.refunds, hasLength(2));
    expect(text(tester, 'refunded_3'), 'Given back: €5.00');

    // The next one is new.
    await tap(tester, 'refund_3');
    expect(key('refund_problem'), findsNothing);
  });

  testWidgets('a refused refund can be changed', (tester) async {
    await open(tester);
    await tap(tester, 'refund_3');
    await type(tester, 'refund_reason_field', 'Cold soup');
    repository.errors.add(failure(.conflict, {'amount': 'left'}));
    await tap(tester, 'refund_save_button');
    expect(text(tester, 'refund_problem'), contains('Less than this'));

    // A colleague has given some of it back, and the dialog follows.
    await repository.refund(
      RefundPaymentRequest(
        key: .random(),
        paymentId: 3,
        method: .cash,
        amount: euros(1000),
        reason: 'Late',
      ),
    );
    await tap(tester, 'refund_save_button');
    expect(find.text('Card, up to €5.90'), findsOneWidget);
    expect(find.text('Type an amount up to €5.90.'), findsOneWidget);
    repository.refunds.removeAt(1);
    await type(tester, 'refund_amount_field', '1');
    await tap(tester, 'refund_save_button');
    final keys = {for (final refund in repository.refunds) refund.key};
    expect(keys, hasLength(3));
    expect(text(tester, 'refunded_3'), 'Given back: €11.00');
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

  testWidgets('an answer after the end of the session closes nothing', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'refund_3');
    await type(tester, 'refund_reason_field', 'Cold soup');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(key('refund_save_button'));
    await tester.pump();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .popUntil((route) => route.isFirst);
    await tester.pump(const Duration(seconds: 1));
    answer.complete();
    await tester.pumpAndSettle();
    expect(key('refund_save_button'), findsNothing);
    expect(key('paid_button'), findsOneWidget);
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
    expect(key('refund_1'), findsNothing);
    await tap(tester, 'paid_more_button');
    expect(key('refund_1'), findsOneWidget);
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
    await checkEverywhere(tester, repository, () async {
      await tap(tester, 'paid_button');
      await tap(tester, 'refund_2');
      await tap(tester, 'refund_save_button');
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
