import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

/// Other tests rely on the fake to refuse what the server refuses.
void main() {
  late FakeBillRepository repository;
  setUp(
    () => repository = FakeBillRepository(
      bills: [
        sampleBill('1', orders: [sampleOrder(1), sampleOrder(2)]),
        sampleBill('2', orders: [sampleOrder(3)]),
      ],
      tables: [for (final name in '123'.split('')) sampleTable(name)],
    ),
  );
  RecordPaymentRequest payment(String table, int cents) => RecordPaymentRequest(
    key: PaymentKey.random(),
    billId: 'b$table',
    method: .cash,
    amount: euros(cents),
  );
  String due() => repository.bills
      .map((bill) => '${bill.table.table.name}:${bill.due.minorUnits}')
      .join(' ');

  test('counts a payment once, and closes a bill that is paid', () async {
    final part = payment('1', 1000);
    repository.lostAnswers = 1;
    final lost = await repository.pay(part);
    expect(lost.errorOrNull?.code, ApiErrorCode.networkError);
    expect((await repository.pay(part)).isOk, isTrue);
    expect(due(), '1:2180 2:1590');
    final tooMuch = await repository.pay(payment('1', 2181));
    expect(tooMuch.errorOrNull?.code, ApiErrorCode.conflict);
    await repository.pay(payment('1', 2180));
    expect(due(), '2:1590');
    final gone = await repository.pay(payment('1', 1));
    expect(gone.errorOrNull?.code, ApiErrorCode.notFound);
  });

  test('moves bills and orders, unless part payments prevent it', () async {
    await repository.moveOrder('o1', 't3');
    expect(due(), '1:1590 2:1590 3:1590');
    await repository.pay(payment('1', 100));
    await repository.pay(payment('2', 100));
    for (final result in [
      await repository.moveBill('b1', 't2'),
      await repository.moveOrder('o2', 't3'),
    ]) {
      expect(result.errorOrNull?.fieldErrors, contains('payments'));
    }
    await repository.moveBill('b1', 't3');
    expect(due(), '3:3080 2:1490');
    expect(repository.bills.first.id, 'b1'); // The one with the payment.
    await repository.moveBill('b1', 't3'); // It is there already.
    expect(due(), '3:3080 2:1490');
  });
}
