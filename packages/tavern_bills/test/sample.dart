import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final noon = DateTime.utc(2030, 1, 1, 12);

Money euros(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

BillTableDto sampleTable(String name) => BillTableDto(
  id: 't$name',
  table: GuestTableDto(name: name, zone: 'Terrace'),
);

/// Three lagers and a soup, for 15.90 in all.
OrderDto sampleOrder(int number, {OrderStatus status = .served}) => OrderDto(
  id: 'o$number',
  number: number,
  table: const GuestTableDto(name: '1', zone: 'Terrace'),
  status: status,
  placedAt: noon,
  lines: [
    OrderLineDto(
      name: LocalizedText(const {'en': 'House lager', 'sl': 'Hišno pivo'}),
      quantity: 3,
      unitPrice: euros(380),
      position: 0,
    ),
    OrderLineDto(
      name: LocalizedText(const {'en': 'Soup', 'sl': 'Juha'}),
      quantity: 1,
      unitPrice: euros(450),
      position: 1,
    ),
  ],
  note: null,
  total: euros(1590),
);

BillDto sampleBill(
  String table, {
  required List<OrderDto> orders,
  List<PaymentDto> payments = const [],
  bool isTakeaway = false,
}) {
  final total = orders.fold(euros(0), (sum, order) => sum + order.total);
  return BillDto(
    id: 'b$table',
    table: isTakeaway
        ? BillTableDto(
            id: 'b$table',
            table: GuestTableDto(name: table, zone: null, isTakeaway: true),
          )
        : sampleTable(table),
    openedAt: noon,
    orders: orders,
    payments: payments,
    total: total,
    due: payments.fold(total, (sum, paid) => sum - paid.amount),
  );
}

ApiError failure(
  ApiErrorCode code, [
  Map<String, String> fieldErrors = const {},
]) => ApiError(code: code, message: 'Failed.', fieldErrors: fieldErrors);

/// [bill] while a guest is on the payment page.
BillDto paidOnline(BillDto bill) => BillDto(
  id: bill.id,
  table: bill.table,
  openedAt: bill.openedAt,
  orders: bill.orders,
  payments: bill.payments,
  total: bill.total,
  due: bill.due,
  isPayingOnline: true,
);

MoneyBackDto sampleMoneyBack(String id) => MoneyBackDto(
  id: id,
  table: sampleTable('3').table,
  amount: euros(760),
  paidAt: noon,
);

/// A bill that was paid with 15.90, with the number of its table as the id of
/// the payment.
PaidBillDto samplePaidBill(
  String table, {
  int hour = 12,
  PaymentMethod method = .card,
  bool canUndo = true,
}) => PaidBillDto(
  id: 'b$table',
  table: sampleTable(table).table,
  closedAt: DateTime(2030, 1, 1, hour),
  total: euros(1590),
  payments: [
    PaymentDto(
      method: method,
      amount: euros(1590),
      id: int.parse(table),
      canUndo: canUndo,
    ),
  ],
);
