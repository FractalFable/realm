import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'orders.dart';
import 'tables.dart';

/// A table as every staff member sees it: without its code.
@immutable
class const BillTableDto({
  required final String id,
  required final GuestTableDto table,
}) {
  /// Decodes a [BillTableDto] from JSON.
  factory BillTableDto.fromJson(Map<String, Object?> json) => BillTableDto(
    id: field(json, 'id'),
    table: GuestTableDto.fromJson(field(json, 'table')),
  );

  /// Serializes this table to JSON.
  Map<String, Object?> toJson() => {'id': id, 'table': table.toJson()};

  @override
  bool operator ==(Object other) =>
      other is BillTableDto && other.id == id && other.table == table;

  @override
  int get hashCode => Object.hash(id, table);
}

/// Money that a staff member took for a bill.
@immutable
class const PaymentDto({
  required final PaymentMethod method,
  required final Money amount,
}) {
  /// Decodes a [PaymentDto] from JSON.
  factory PaymentDto.fromJson(Map<String, Object?> json) => PaymentDto(
    method: PaymentMethod.fromName(field(json, 'method')),
    amount: Money.fromJson(field(json, 'amount')),
  );

  /// Serializes this payment to JSON.
  Map<String, Object?> toJson() => {
    'method': method.name,
    'amount': amount.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is PaymentDto && other.method == method && other.amount == amount;

  @override
  int get hashCode => Object.hash(method, amount);
}

/// What a table has ordered and paid so far.
@immutable
class BillDto({
  required final String id,

  /// Where the guests sit now.
  required final BillTableDto table,
  required final DateTime openedAt,
  required List<OrderDto> orders,
  required List<PaymentDto> payments,

  /// The price of all [orders]. Computed by the server, as is [due].
  required final Money total,

  /// What is left to pay. Never negative, and 0 only while a bill whose orders
  /// cost nothing waits for them to be served.
  required final Money due,
}) {
  /// Decodes a [BillDto] from JSON.
  factory BillDto.fromJson(Map<String, Object?> json) => BillDto(
    id: field(json, 'id'),
    table: BillTableDto.fromJson(field(json, 'table')),
    openedAt:
        DateTime.tryParse(field(json, 'openedAt')) ??
        (throw ArgumentError.value(
          json['openedAt'],
          'openedAt',
          'Expected a time.',
        )),
    orders: listField(json, 'orders', OrderDto.fromJson),
    payments: listField(json, 'payments', PaymentDto.fromJson),
    total: Money.fromJson(field(json, 'total')),
    due: Money.fromJson(field(json, 'due')),
  );

  /// Oldest first, without cancelled ones.
  final List<OrderDto> orders = List.unmodifiable(orders);

  /// Oldest first. A bill that is paid in full is closed, so these are parts.
  final List<PaymentDto> payments = List.unmodifiable(payments);

  /// Serializes this bill to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'table': table.toJson(),
    'openedAt': openedAt.toUtc().toIso8601String(),
    'orders': [for (final order in orders) order.toJson()],
    'payments': [for (final payment in payments) payment.toJson()],
    'total': total.toJson(),
    'due': due.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is BillDto &&
      other.id == id &&
      other.table == table &&
      other.openedAt.isAtSameMomentAs(openedAt) &&
      listEquals(other.orders, orders) &&
      listEquals(other.payments, payments) &&
      other.total == total &&
      other.due == due;

  @override
  int get hashCode => Object.hash(id, table, total, due);

  @override
  String toString() => 'BillDto($id, due $due)';
}

/// Every open bill, and where bills can move to.
@immutable
class OpenBillsDto({
  required List<BillDto> bills,
  required List<BillTableDto> tables,
}) {
  /// Decodes an [OpenBillsDto] from JSON.
  factory OpenBillsDto.fromJson(Map<String, Object?> json) => OpenBillsDto(
    bills: listField(json, 'bills', BillDto.fromJson),
    tables: listField(json, 'tables', BillTableDto.fromJson),
  );

  /// In the order of [tables].
  final List<BillDto> bills = List.unmodifiable(bills);

  /// Every table of the venue: by zone, starting with none, then by name.
  final List<BillTableDto> tables = List.unmodifiable(tables);

  /// Serializes these bills to JSON.
  Map<String, Object?> toJson() => {
    'bills': [for (final bill in bills) bill.toJson()],
    'tables': [for (final table in tables) table.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is OpenBillsDto &&
      listEquals(other.bills, bills) &&
      listEquals(other.tables, tables);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(bills), Object.hashAll(tables));
}

/// Records money that a guest has paid.
///
/// A bill closes by itself once nothing is due: after a payment, and after an
/// order on it was served, cancelled or moved away.
@immutable
class RecordPaymentRequest({
  /// Sending the same one again never counts the money twice.
  required final PaymentKey key,
  required final String billId,
  required final PaymentMethod method,

  /// All that is due, or a part of it. Never more.
  required final Money amount,
}) {
  this {
    if (amount.minorUnits < 1) {
      throw ArgumentError.value(amount, 'amount', 'Expected some money.');
    }
  }

  /// Decodes a [RecordPaymentRequest] from JSON.
  factory RecordPaymentRequest.fromJson(Map<String, Object?> json) =>
      RecordPaymentRequest(
        key: PaymentKey.fromJson(json['key']),
        billId: field(json, 'billId'),
        method: PaymentMethod.fromName(field(json, 'method')),
        amount: Money.fromJson(field(json, 'amount')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'key': key.toJson(),
    'billId': billId,
    'method': method.name,
    'amount': amount.toJson(),
  };
}

/// Moves a whole bill to another table, or one order to another table's bill.
@immutable
class const MoveToTableRequest(
  /// The bill or the order.
  final String id, {
  required final String tableId,
}) {
  /// Decodes a [MoveToTableRequest] from JSON.
  factory MoveToTableRequest.fromJson(Map<String, Object?> json) =>
      MoveToTableRequest(field(json, 'id'), tableId: field(json, 'tableId'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'tableId': tableId};
}
