import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeBillRepository repository;
  late BillsCubit cubit;
  late int refusals;
  setUp(() {
    repository = FakeBillRepository(
      bills: [
        sampleBill('1', orders: [sampleOrder(1), sampleOrder(2)]),
        sampleBill('2', orders: [sampleOrder(3)]),
      ],
      tables: [for (final name in '123'.split('')) sampleTable(name)],
    );
    refusals = 0;
    cubit = BillsCubit(repository, onRefused: () => refusals++);
    addTearDown(repository.close);
  });
  BillDto bill([String table = '1']) => cubit.state.bill('b$table')!;

  /// What is due at each table.
  String? due() => cubit.state.open?.bills
      .map((bill) => '${bill.table.table.name}:${bill.due.minorUnits}')
      .join(' ');

  Future<void> connect() async {
    addTearDown(cubit.close);
    cubit.start();
    repository.say(const LiveConnected());
    await pumpEventQueue();
  }

  test('undoes a part payment, and one that closed the bill', () async {
    await connect();
    await cubit.pay(bill(), .cash, euros(1000));
    expect(await cubit.undo(bill(), bill().payments.single), isNull);
    expect(due(), '1:3180 2:1590');

    await cubit.pay(bill('2'), .cash, euros(1590));
    expect(due(), '1:3180');
    final paid = cubit.paidBills();
    addTearDown(paid.close);
    await paid.load();
    await paid.undo(paid.state.paid!.bills.single.payments.single);
    await pumpEventQueue();
    expect(due(), '1:3180 2:1590');

    repository.errors.add(failure(.unauthorized));
    await paid.load();
    expect(refusals, 1);
  });

  test('an undo that is not sent does not look like a success', () async {
    await connect();
    await cubit.pay(bill(), .cash, euros(1000));
    final payment = bill().payments.single;
    final other = cubit.pay(bill(), .card, euros(100));
    expect(await cubit.undo(bill(), payment), isNotNull);
    await other;
    expect(due(), '1:2080 2:1590');
  });

  test('a payment that was undone before its answer is a new one', () async {
    await connect();
    repository.lostAnswers = 1;
    await cubit.pay(bill(), .cash, euros(1000));
    expect(cubit.state.unanswered, hasLength(1));
    expect(due(), '1:2180 2:1590'); // It did arrive.
    await cubit.undo(bill(), bill().payments.single);
    expect(due(), '1:3180 2:1590');

    final first = await cubit.pay(bill(), .cash, euros(1000));
    expect(first, isA<PaymentRefused>());
    expect(cubit.state.lost, isEmpty); // Nobody has lost anything.
    final next = await cubit.pay(bill(), .cash, euros(1000));
    expect(next, isA<PaymentRecorded>());
    expect(due(), '1:2180 2:1590');
  });

  test('remembers a refund without an answer, also in a new list', () async {
    await connect();
    await cubit.pay(bill('2'), .cash, euros(1590));
    final paid = cubit.paidBills();
    await paid.load();
    final payment = paid.state.paid!.bills.single.payments.single;
    final request = RefundPaymentRequest(
      key: .random(),
      paymentId: payment.id!,
      method: .cash,
      amount: euros(500),
      reason: 'Cold soup',
    );
    repository.lostAnswers = 1;
    await paid.refund(request);
    await paid.close();
    final again = cubit.paidBills();
    addTearDown(again.close);
    expect(again.unansweredOf(payment), request);
  });

  group('states', () {
    late OpenBillsDto open;
    setUp(
      () => open = OpenBillsDto(
        bills: repository.bills,
        tables: repository.tables,
      ),
    );
    final offline = failure(.networkError);
    blocTest<BillsCubit, BillsState>(
      'loads after an error',
      build: () => cubit,
      setUp: () => repository.errors.add(offline),
      act: (cubit) async {
        await cubit.refresh();
        await cubit.refresh();
      },
      expect: () => [BillsState(error: offline), BillsState(open: open)],
    );
    blocTest<BillsCubit, BillsState>(
      'keeps the bills when a later fetch fails, and marks a busy one',
      build: () => cubit,
      seed: () => BillsState(open: open),
      setUp: () => repository.errors.addAll([failure(.conflict), offline]),
      act: (cubit) => cubit.moveBill(open.bills.first, sampleTable('3')),
      expect: () => [
        BillsState(open: open, busy: const {'b1'}),
        BillsState(open: open, busy: const {'b1'}, error: offline),
        BillsState(open: open, error: offline),
      ],
    );
  });

  test('fetches after a connect and after each kind of event', () async {
    await connect();
    expect((due(), cubit.state.isLive), ('1:3180 2:1590', true));
    final before = repository.fetches;
    repository.sayChanged('menu.changed');
    await pumpEventQueue();
    expect(repository.fetches, before);
    repository
      ..bills = [repository.bills.last]
      ..sayChanged();
    await pumpEventQueue();
    expect(due(), '2:1590');
    repository
      ..bills = []
      ..sayChanged(ordersChangedEvent);
    await pumpEventQueue();
    expect(due(), '');
    final empty = repository.fetches;
    repository.sayChanged(tablesChangedEvent);
    await pumpEventQueue();
    expect(repository.fetches, empty + 1);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  testWidgets('asks now and then while there is no connection', (tester) async {
    cubit.start();
    await tester.pump();
    expect(repository.fetches, 1);
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump();
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
    repository.say(const LiveLost());
    await tester.pump();
    expect(cubit.state.isLive, isFalse);
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 4);
    unawaited(cubit.close());
    await tester.pump();
  });

  test('fetches once more if something changes meanwhile', () async {
    final answer = Completer<void>();
    repository.delay = answer.future;
    cubit.start();
    repository
      ..bills = []
      ..sayChanged()
      ..sayChanged();
    await pumpEventQueue();
    expect(repository.fetches, 1);
    answer.complete();
    await pumpEventQueue();
    expect((due(), repository.fetches), ('', 2));
    await cubit.close();
  });

  group('pay', () {
    test('takes a part with its own key each time, then the rest', () async {
      await connect();
      for (var i = 0; i < 2; i++) {
        final result = await cubit.pay(bill(), .cash, euros(1000));
        expect(result, isA<PaymentRecorded>());
      }
      expect(due(), '1:1180 2:1590');
      expect(repository.recorded, hasLength(2));
      await cubit.pay(bill(), .card, euros(1180));
      expect(due(), '2:1590');
      expect(cubit.state.busy, isEmpty);
    });

    test('does nothing on a double tap', () async {
      await connect();
      final first = cubit.pay(bill(), .cash, euros(1000));
      expect(cubit.state.busy, {'b1'});
      expect(await cubit.pay(bill(), .cash, euros(1000)), isNull);
      // It has not moved, so nobody may be told so.
      expect(await cubit.moveBill(bill(), sampleTable('3')), isNotNull);
      await first;
      expect(repository.sent, hasLength(1));
      expect(due(), '1:2180 2:1590');
    });

    for (final code in <ApiErrorCode>[
      .networkError,
      .serviceUnavailable,
      .internalError,
    ]) {
      test('sends the same key again after ${code.name}', () async {
        await connect();
        repository.errors.add(failure(code));
        final lost = await cubit.pay(bill(), .cash, euros(1000));
        expect(lost, isA<PaymentUnanswered>());
        expect(cubit.state.unanswered['b1'], lost!.request);
        await cubit.pay(bill(), .cash, euros(1000));
        expect(repository.sent.map((sent) => sent.key).toSet(), hasLength(1));
        expect(cubit.state.unanswered, isEmpty);
        expect(due(), '1:2180 2:1590');
      });
    }

    test('never counts money twice if only the answer got lost', () async {
      await connect();
      repository.lostAnswers = 2;
      await cubit.pay(bill(), .cash, euros(1000));
      await cubit.pay(bill(), .cash, euros(1000));
      expect(cubit.state.unanswered, hasLength(1));
      final result = await cubit.pay(bill(), .cash, euros(1000));
      expect(result, isA<PaymentRecorded>());
      expect((repository.sent.length, repository.recorded.length), (3, 1));
      expect(due(), '1:2180 2:1590');
    });

    test('settles a lost payment instead of taking another one', () async {
      await connect();
      repository.lostAnswers = 1;
      final lost = await cubit.pay(bill(), .cash, euros(1000));
      final result = await cubit.pay(bill(), .card, euros(3000));
      expect(result, isA<PaymentRecorded>());
      expect(result!.request, lost!.request);
      expect(repository.recorded.values, [lost.request]);
      expect(due(), '1:2180 2:1590');
    });

    test('takes another one once the lost one is refused', () async {
      await connect();
      repository.errors.add(failure(.networkError));
      final lost = await cubit.pay(bill(), .cash, euros(1000));
      repository.errors.add(failure(.conflict, const {'amount': 'due'}));
      final result = await cubit.pay(bill(), .cash, euros(500));
      expect(result, isA<PaymentRecorded>());
      expect(result!.request.amount, euros(500));
      expect(result.request.key, isNot(lost!.request.key));
      expect(repository.sent, hasLength(3));
      expect(cubit.state.unanswered, isEmpty);
      expect(cubit.state.lost.single.request, lost.request);
      cubit.dismiss(cubit.state.lost.single);
      expect(cubit.state.lost, isEmpty);
    });

    test('takes nothing while the lost one stays without an answer', () async {
      await connect();
      repository.errors.add(failure(.networkError));
      final lost = await cubit.pay(bill(), .cash, euros(1000));
      repository.errors.add(failure(.networkError));
      final result = await cubit.pay(bill(), .card, euros(1000));
      expect(result, isA<PaymentUnanswered>());
      expect(repository.sent, [lost!.request, lost.request]);
      expect(cubit.state.unanswered['b1'], lost.request);
      // Another bill has nothing to do with it.
      await cubit.pay(bill('2'), .card, euros(1590));
      expect(due(), '1:3180');
    });

    for (final code in <ApiErrorCode>[
      .conflict,
      .notFound,
      .validationFailed,
    ]) {
      test('makes a new key after ${code.name}', () async {
        await connect();
        repository.errors.add(failure(code, const {'bill': 'x'}));
        final result = await cubit.pay(bill(), .cash, euros(1000));
        expect((result! as PaymentRefused).error.code, code);
        expect(cubit.state.unanswered, isEmpty);
        await cubit.pay(bill(), .cash, euros(1000));
        expect(repository.sent.map((sent) => sent.key).toSet(), hasLength(2));
      });
    }

    test('keeps the key if a proxy says that there is no such route', () async {
      await connect();
      repository.lostAnswers = 1;
      final lost = await cubit.pay(bill(), .cash, euros(1000));
      repository.errors.add(failure(.notFound));
      final result = await cubit.pay(bill(), .cash, euros(1000));
      expect(result, isA<PaymentUnanswered>());
      expect(cubit.state.unanswered['b1'], lost!.request);
    });

    test('asks by itself once the bill is closed', () async {
      await connect();
      repository.lostAnswers = 1;
      await cubit.pay(bill(), .cash, euros(3180));
      expect(due(), '2:1590');
      expect(repository.sent, hasLength(2));
      expect(cubit.state.unanswered, isEmpty);
      expect(cubit.state.lost, isEmpty); // It is recorded.
    });

    test('says so if a colleague closed the bill without it', () async {
      await connect();
      repository.errors.add(failure(.networkError));
      final lost = await cubit.pay(bill(), .cash, euros(1000));
      repository
        ..bills = [repository.bills.last]
        ..sayChanged();
      await pumpEventQueue();
      expect(cubit.state.unanswered, isEmpty);
      expect(cubit.state.lost, [
        (request: lost!.request, table: sampleTable('1')),
      ]);
      expect(cubit.state.busy, isEmpty);
      expect(repository.sent, hasLength(2));
    });

    testWidgets('asks again later while there is no answer', (tester) async {
      cubit.start();
      repository.say(const LiveConnected());
      await tester.pump();
      repository.errors.add(failure(.networkError));
      await cubit.pay(bill(), .cash, euros(1000));
      repository
        ..bills = [repository.bills.last]
        ..lostAnswers = 1
        ..sayChanged();
      await tester.pump();
      expect(cubit.state.unanswered, hasLength(1));
      await tester.pump(cubit.pollEvery);
      expect(cubit.state.unanswered, isEmpty);
      expect(cubit.state.lost, hasLength(1));
      final fetches = repository.fetches;
      await tester.pump(cubit.pollEvery * 2);
      expect(repository.fetches, fetches);
      unawaited(cubit.close());
      await tester.pump();
    });
  });

  test('moves a bill or an order, and says why it could not', () async {
    await connect();
    final order = bill().orders.first;
    expect(await cubit.moveOrder(bill(), order, sampleTable('3')), isNull);
    expect(due(), '1:1590 2:1590 3:1590');
    expect(await cubit.moveBill(bill(), sampleTable('2')), isNull);
    expect(due(), '2:3180 3:1590');
    await cubit.pay(bill('2'), .cash, euros(2000));
    final error = await cubit.moveOrder(
      bill('2'),
      bill('2').orders.first,
      sampleTable('1'),
    );
    expect(error?.fieldErrors, contains('payments'));
    expect(due(), '2:1180 3:1590');
    expect(cubit.state.busy, isEmpty);
  });

  test('reports a refusal, also after it has closed', () async {
    await connect();
    repository.errors.add(failure(.forbidden));
    await cubit.moveBill(bill(), sampleTable('3'));
    expect(refusals, 1);
    repository.errors.add(failure(.unauthorized));
    await cubit.refresh();
    expect(refusals, 2);

    final answer = Completer<void>();
    repository
      ..delay = answer.future
      ..errors.add(failure(.unauthorized));
    final paying = cubit.pay(bill(), .cash, euros(1000));
    await cubit.close();
    answer.complete();
    expect(await paying, isA<PaymentUnanswered>());
    expect(refusals, 3);
  });
}
