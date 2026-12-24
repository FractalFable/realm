import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeBillRepository repository;
  late PaidBillsCubit cubit;
  late Map<int, RefundPaymentRequest> unanswered;
  late int refusals;
  late int reopened;
  setUp(() {
    repository = FakeBillRepository()
      ..paidBills = [for (var i = 5; i > 0; i--) samplePaidBill('$i', hour: i)]
      ..paidPageSize = 2;
    refusals = 0;
    reopened = 0;
    unanswered = {};
    cubit = PaidBillsCubit(
      repository,
      unanswered: unanswered,
      onRefused: () => refusals++,
      onReopened: () => reopened++,
    );
    addTearDown(cubit.close);
  });
  String ids() => cubit.state.paid!.bills.map((bill) => bill.id).join(' ');
  PaymentDto payment(int bill) => cubit.state.paid!.bills[bill].payments.single;
  RefundPaymentRequest refund(int cents) => RefundPaymentRequest(
    key: PaymentKey.random(),
    paymentId: payment(0).id!,
    method: .cash,
    amount: euros(cents),
    reason: 'Cold soup',
  );

  test('loads the newest, and older ones on request', () async {
    await cubit.loadMore(); // Nothing is there yet.
    expect(cubit.state.paid, isNull);
    await cubit.load();
    expect((ids(), cubit.state.paid!.hasMore), ('b5 b4', true));
    await cubit.loadMore();
    await cubit.loadMore();
    expect((ids(), cubit.state.paid!.hasMore), ('b5 b4 b3 b2 b1', false));
    await cubit.load();
    expect(ids(), 'b5 b4');
  });

  test('a failed fetch keeps what is there', () async {
    final offline = failure(.networkError);
    repository.errors.add(offline);
    await cubit.load();
    expect(cubit.state, PaidBillsState(error: offline));
    await cubit.load();
    final paid = cubit.state.paid;
    expect(cubit.state, PaidBillsState(paid: paid));
    repository.errors.add(offline);
    await cubit.loadMore();
    expect(cubit.state, PaidBillsState(paid: paid, error: offline));
  });

  test('undoing the last bill here still finds older ones', () async {
    await cubit.load();
    expect(await cubit.undo(payment(1)), isNull);
    expect((ids(), reopened), ('b5 b3', 1));
    await cubit.loadMore();
    expect(ids(), 'b5 b3 b2 b1');
    // Somebody else was faster, so the list changes here too.
    final gone = payment(0);
    await repository.undoPayment(gone.id!);
    expect(await cubit.undo(gone), isNull);
    expect(ids(), 'b3 b2');
  });

  test('starts from the top after a change that it could not see', () async {
    await cubit.load();
    // The answer to the undo arrives, but not the new list.
    repository.fetchErrors.addAll([
      failure(.networkError),
      failure(.networkError),
    ]);
    expect(await cubit.undo(payment(1)), isNull);
    expect(
      (ids(), cubit.state.error?.code),
      ('b5 b4', ApiErrorCode.networkError),
    );
    await cubit.loadMore();
    await cubit.loadMore();
    expect((ids(), cubit.state.error), ('b5 b3', null));
    await cubit.loadMore();
    expect(ids(), 'b5 b3 b2 b1');
  });

  test('starts from the top if a colleague opened the last bill', () async {
    await cubit.load();
    await repository.undoPayment(4);
    await cubit.loadMore();
    expect((ids(), cubit.state.paid!.hasMore), ('b5 b3', true));
    await cubit.loadMore();
    expect(ids(), 'b5 b3 b2 b1');

    // And it is paid again, so that everything comes after it.
    await cubit.load();
    final [first, second, ...others] = repository.paidBills;
    repository.paidBills = [second, first, ...others];
    await cubit.loadMore();
    expect(ids(), 'b3 b5');
  });

  test('a refund without an answer can go again, and counts once', () async {
    await cubit.load();
    final request = refund(500);
    repository.lostAnswers = 1;
    final lost = await cubit.refund(request);
    expect(isRefusal(lost!), isFalse);
    expect(cubit.unansweredOf(payment(0)), request);
    expect(payment(0).refunded, euros(500));
    expect(await cubit.refund(request), isNull);
    expect(cubit.unansweredOf(payment(0)), isNull);
    expect(payment(0).refunded, euros(500));
    final refused = await cubit.refund(refund(1091));
    expect(isRefusal(refused!), isTrue);
    expect(await cubit.refund(refund(1090)), isNull);
    expect(payment(0).left, euros(0));
  });

  test('does one thing at a time', () async {
    await cubit.load();
    final answer = Completer<void>();
    repository.delay = answer.future;
    final first = cubit.refund(refund(100));
    await pumpEventQueue();
    expect(cubit.state.isBusy, isTrue);
    await cubit.load();
    // It was not even sent, so this must not look like a success.
    expect(await cubit.refund(refund(100)), isNotNull);
    expect(repository.refunds, hasLength(1));
    answer.complete();
    await first;
    expect(cubit.state.isBusy, isFalse);
  });

  test('tells about a refusal, also when closed', () async {
    await cubit.load();
    final answer = Completer<void>();
    repository
      ..delay = answer.future
      ..errors.add(failure(.unauthorized));
    final result = cubit.refund(refund(100));
    await cubit.close();
    answer.complete();
    expect((await result)?.code, ApiErrorCode.unauthorized);
    expect(refusals, 1);
  });
}
