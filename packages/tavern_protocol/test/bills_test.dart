import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

const _table = BillTableDto(
  id: 't1',
  table: GuestTableDto(name: '12', zone: 'Terrace'),
);

final _bill = BillDto(
  id: 'b1',
  table: _table,
  openedAt: DateTime.utc(2030, 1, 2, 3, 4),
  orders: [
    OrderDto(
      id: 'o1',
      number: 7,
      table: _table.table,
      status: .served,
      placedAt: DateTime.utc(2030, 1, 2, 3, 4),
      lines: [
        OrderLineDto(
          name: LocalizedText(const {'en': 'Lager', 'sl': 'Pivo'}),
          quantity: 2,
          unitPrice: _eur(380),
        ),
      ],
      note: null,
      total: _eur(760),
    ),
  ],
  payments: [
    PaymentDto(method: .card, amount: _eur(300), id: 5, canUndo: true),
  ],
  total: _eur(760),
  due: _eur(460),
  isPayingOnline: true,
);

final _moneyBack = MoneyBackDto(
  id: 'm1',
  table: _table.table,
  amount: _eur(500),
  paidAt: DateTime.utc(2030, 1, 2, 4),
);

final _payment = RecordPaymentRequest(
  key: .random(),
  billId: 'b1',
  method: .cash,
  amount: _eur(460),
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('open bills survive the trip', () {
    final bills = OpenBillsDto(
      bills: [_bill],
      tables: const [_table],
      moneyBack: [_moneyBack],
    );
    final sent = getOpenBills.decodeResponse(_wire(bills.toJson()));
    expect(sent, bills);
    expect(sent.hashCode, bills.hashCode);
    expect(sent, isNot(OpenBillsDto(bills: [_bill], tables: const [_table])));
    expect(sent.bills.single.isPayingOnline, isTrue);
  });

  test('staff learn where a table is on the floor plan', () {
    const spot = TableSpot(x: 1, y: 2, width: 4, height: 5, shape: .round);
    final placed = BillTableDto(id: 't1', table: _table.table, spot: spot);
    final sent = BillTableDto.fromJson(_wire(placed.toJson()));
    expect(sent, placed);
    expect(sent.hashCode, placed.hashCode);
    expect(sent.spot, spot);
    expect(sent, isNot(_table));
    expect(BillTableDto.fromJson(_wire(_table.toJson())).spot, isNull);
    expect(
      () => BillTableDto.fromJson({..._table.toJson(), 'spot': 5}),
      _refuses('spot'),
    );
  });

  test('money to give back survives the trip', () {
    final sent = finishMoneyBack.decodeRequest(
      _wire(const FinishMoneyBackRequest('m1').toJson()),
    );
    expect(sent.id, 'm1');
    for (final (field, value) in [
      ('id', null),
      ('table', '12'),
      ('amount', 5),
      ('paidAt', 'soon'),
    ]) {
      expect(
        () => MoneyBackDto.fromJson({..._moneyBack.toJson(), field: value}),
        _refuses(field),
      );
    }
  });

  test('paid bills survive the trip', () {
    final paid = PaidBillDto(
      id: 'b1',
      table: _table.table,
      closedAt: DateTime.utc(2030, 1, 2, 4),
      total: _eur(760),
      payments: _bill.payments,
    );
    final page = PaidBillsDto(bills: [paid], hasMore: true);
    final sent = getPaidBills.decodeResponse(_wire(page.toJson()));
    expect(sent, page);
    expect(sent.hashCode, page.hashCode);
    expect(sent, isNot(PaidBillsDto(bills: const [], hasMore: true)));
    expect(sent.bills.single.payments.single.canUndo, isTrue);
    for (final (field, value) in [
      ('closedAt', 'soon'),
      ('table', '12'),
      ('payments', null),
    ]) {
      expect(
        () => PaidBillDto.fromJson({...paid.toJson(), field: value}),
        _refuses(field),
      );
    }
    for (final after in [null, 'b1']) {
      final request = PaidBillsRequest(after: after);
      expect(getPaidBills.decodeRequest(_wire(request.toJson())).after, after);
    }
  });

  test('a refund survives the trip', () {
    final request = RefundPaymentRequest(
      key: .random(),
      paymentId: 5,
      method: .card,
      amount: _eur(250),
      reason: 'Cold soup',
    );
    final json = _wire(request.toJson());
    expect(refundPayment.decodeRequest(json).toJson(), json);
    for (final (field, value) in [
      ('key', 'short'),
      ('paymentId', '5'),
      ('method', 'shells'),
      ('amount', _eur(0).toJson()),
      ('amount', _eur(-5).toJson()),
      ('reason', null),
      ('reason', ' Cold soup'),
      ('reason', ''),
      ('reason', 'x' * 201),
    ]) {
      expect(
        () => refundPayment.decodeRequest({...json, field: value}),
        _refuses(field),
      );
    }
  });

  test('a payment says what is left of it', () {
    final paid = PaymentDto(method: .cash, amount: _eur(500), id: 1);
    final less = PaymentDto(
      method: .cash,
      amount: _eur(500),
      id: 1,
      refunded: _eur(200),
    );
    expect((paid.left, less.left), (_eur(500), _eur(300)));
    expect(less, isNot(paid));
    final sent = PaymentDto.fromJson(_wire(less.toJson()));
    expect((sent, sent.hashCode), (less, less.hashCode));
  });

  test('undoing a payment survives the trip', () {
    final json = _wire(const UndoPaymentRequest(5).toJson());
    expect(undoPayment.decodeRequest(json).paymentId, 5);
    expect(
      () => UndoPaymentRequest.fromJson({'paymentId': '5'}),
      _refuses('paymentId'),
    );
    // An older server says less.
    final old = {..._bill.payments.single.toJson()}
      ..remove('id')
      ..remove('canUndo');
    expect(
      PaymentDto.fromJson(old),
      PaymentDto(method: .card, amount: _eur(300)),
    );
  });

  test('a damaged bill names the field', () {
    for (final (field, value) in [
      ('id', 1),
      ('openedAt', 'soon'),
      ('orders', null),
      ('payments', 'none'),
      ('due', 460),
    ]) {
      expect(
        () => BillDto.fromJson({..._bill.toJson(), field: value}),
        _refuses(field),
      );
    }
  });

  test('requests survive the trip', () {
    final sent = recordPayment.decodeRequest(_wire(_payment.toJson()));
    expect(sent.key, _payment.key);
    expect(
      (sent.billId, sent.method, sent.amount),
      ('b1', PaymentMethod.cash, _eur(460)),
    );
    final move = moveBill.decodeRequest(
      _wire(const MoveToTableRequest('b1', tableId: 't2').toJson()),
    );
    expect((move.id, move.tableId), ('b1', 't2'));
  });

  test('refuses a payment that makes no sense', () {
    for (final (key, value, field) in [
      ('amount', _eur(0).toJson(), 'amount'),
      ('amount', _eur(-1).toJson(), 'amount'),
      ('amount', {'minorUnits': 1.5, 'currencyCode': 'EUR'}, 'minorUnits'),
      ('method', 'online', 'method'),
      ('key', 'short', 'key'),
      ('billId', null, 'billId'),
    ]) {
      expect(
        () => RecordPaymentRequest.fromJson({..._payment.toJson(), key: value}),
        _refuses(field),
      );
    }
  });
}
