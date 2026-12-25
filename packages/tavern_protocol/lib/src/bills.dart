import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'orders.dart';
import 'table_spot_json.dart';
import 'tables.dart';

/// A table as every staff member sees it: without its code. A takeaway bill has
/// none, so there this is who collects the order.
@immutable
class const BillTableDto({
  /// For a takeaway bill, the id of the bill.
  required final String id,
  required final GuestTableDto table,

  /// Where it is on the floor plan of its zone, or `null` if it is not there.
  final TableSpot? spot,
}) {
  /// Decodes a [BillTableDto] from JSON.
  factory BillTableDto.fromJson(Map<String, Object?> json) => BillTableDto(
    id: field(json, 'id'),
    table: GuestTableDto.fromJson(field(json, 'table')),
    spot: spotField(json),
  );

  /// Serializes this table to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'table': table.toJson(),
    'spot': ?spotJson(spot),
  };

  @override
  bool operator ==(Object other) =>
      other is BillTableDto &&
      other.id == id &&
      other.table == table &&
      other.spot == spot;

  @override
  int get hashCode => Object.hash(id, table, spot);
}

/// Money that a guest has paid for a bill. Payments that somebody has undone are
/// never shown.
@immutable
class const PaymentDto({
  required final PaymentMethod method,
  required final Money amount,

  /// Says which payment to undo. `null` only for one that is not stored yet.
  final int? id,

  /// Whether [UndoPaymentRequest] can work. It cannot for money that has really
  /// moved: online payments, what is already in a cash report, and every payment
  /// of a bill that guests got something back for.
  final bool canUndo = false,

  /// What the guest got back of [amount], or `null` if nothing.
  final Money? refunded,
}) {
  /// Decodes a [PaymentDto] from JSON.
  factory PaymentDto.fromJson(Map<String, Object?> json) => PaymentDto(
    method: PaymentMethod.fromName(field(json, 'method')),
    amount: Money.fromJson(field(json, 'amount')),
    id: field(json, 'id'),
    canUndo: field<bool?>(json, 'canUndo') ?? false,
    refunded: switch (field<Map<String, Object?>?>(json, 'refunded')) {
      null => null,
      final value => Money.fromJson(value),
    },
  );

  /// What the guest can still get back.
  Money get left => switch (refunded) {
    null => amount,
    final refunded => amount - refunded,
  };

  /// Serializes this payment to JSON.
  Map<String, Object?> toJson() => {
    'method': method.name,
    'amount': amount.toJson(),
    'id': ?id,
    'canUndo': canUndo,
    'refunded': ?refunded?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is PaymentDto &&
      other.method == method &&
      other.amount == amount &&
      other.id == id &&
      other.canUndo == canUndo &&
      other.refunded == refunded;

  @override
  int get hashCode => Object.hash(method, amount, id, canUndo, refunded);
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

  /// Whether a guest is on the payment page for this bill right now. Taking
  /// the money here as well would make them pay twice.
  final bool isPayingOnline = false,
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
    isPayingOnline: field<bool?>(json, 'isPayingOnline') ?? false,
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
    'isPayingOnline': isPayingOnline,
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
      other.due == due &&
      other.isPayingOnline == isPayingOnline;

  @override
  int get hashCode => Object.hash(id, table, total, due, isPayingOnline);

  @override
  String toString() => 'BillDto($id, due $due)';
}

/// Money that a guest paid online although it was no longer due, because the
/// bill was paid in another way meanwhile. Somebody has to give it back.
@immutable
class const MoneyBackDto({
  required final String id,

  /// The table as it was called when the guest started to pay.
  required final GuestTableDto table,
  required final Money amount,
  required final DateTime paidAt,
}) {
  /// Decodes a [MoneyBackDto] from JSON.
  factory MoneyBackDto.fromJson(Map<String, Object?> json) => MoneyBackDto(
    id: field(json, 'id'),
    table: GuestTableDto.fromJson(field(json, 'table')),
    amount: Money.fromJson(field(json, 'amount')),
    paidAt:
        DateTime.tryParse(field(json, 'paidAt')) ??
        (throw ArgumentError.value(
          json['paidAt'],
          'paidAt',
          'Expected a time.',
        )),
  );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'table': table.toJson(),
    'amount': amount.toJson(),
    'paidAt': paidAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is MoneyBackDto &&
      other.id == id &&
      other.table == table &&
      other.amount == amount &&
      other.paidAt.isAtSameMomentAs(paidAt);

  @override
  int get hashCode => Object.hash(id, table, amount);
}

/// Says that a guest has got their money back.
@immutable
class const FinishMoneyBackRequest(final String id) {
  /// Decodes a [FinishMoneyBackRequest] from JSON.
  factory FinishMoneyBackRequest.fromJson(Map<String, Object?> json) =>
      FinishMoneyBackRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// Every open bill, and where bills can move to.
@immutable
class OpenBillsDto({
  required List<BillDto> bills,
  required List<BillTableDto> tables,
  List<MoneyBackDto> moneyBack = const [],
}) {
  /// Decodes an [OpenBillsDto] from JSON.
  factory OpenBillsDto.fromJson(Map<String, Object?> json) => OpenBillsDto(
    bills: listField(json, 'bills', BillDto.fromJson),
    tables: listField(json, 'tables', BillTableDto.fromJson),
    moneyBack: json['moneyBack'] == null
        ? const []
        : listField(json, 'moneyBack', MoneyBackDto.fromJson),
  );

  /// In the order of [tables], and then the takeaway ones, oldest first.
  final List<BillDto> bills = List.unmodifiable(bills);

  /// Every table of the venue: by zone, starting with none, then by name.
  final List<BillTableDto> tables = List.unmodifiable(tables);

  /// What guests paid online for nothing, oldest first.
  final List<MoneyBackDto> moneyBack = List.unmodifiable(moneyBack);

  /// Serializes these bills to JSON.
  Map<String, Object?> toJson() => {
    'bills': [for (final bill in bills) bill.toJson()],
    'tables': [for (final table in tables) table.toJson()],
    'moneyBack': [for (final entry in moneyBack) entry.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is OpenBillsDto &&
      listEquals(other.bills, bills) &&
      listEquals(other.tables, tables) &&
      listEquals(other.moneyBack, moneyBack);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(bills),
    Object.hashAll(tables),
    Object.hashAll(moneyBack),
  );
}

/// Records money that a staff member has taken.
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
    if (method == .online) {
      throw ArgumentError.value(method, 'method', 'Staff cannot take this.');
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

/// Says that a payment never happened, such as after a tap on the wrong button.
@immutable
class const UndoPaymentRequest(
  /// The [PaymentDto.id].
  final int paymentId,
) {
  /// Decodes an [UndoPaymentRequest] from JSON.
  factory UndoPaymentRequest.fromJson(Map<String, Object?> json) =>
      UndoPaymentRequest(field(json, 'paymentId'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'paymentId': paymentId};
}

/// Records money that a guest got back for a bill that stays paid.
@immutable
class RefundPaymentRequest({
  /// Sending the same one again never counts the money twice.
  required final PaymentKey key,

  /// The [PaymentDto.id].
  required final int paymentId,

  /// How the money went back: one of [PaymentMethod.refundMethods]. Tavern
  /// moves no money itself, not even online.
  required final PaymentMethod method,

  /// What is left of the payment, or a part of it. Never more.
  required final Money amount,

  /// Why the guest got it, in one line.
  required final String reason,
}) {
  this {
    if (amount.minorUnits < 1) {
      throw ArgumentError.value(amount, 'amount', 'Expected some money.');
    }
    if (normalizeRefundReason(reason) != reason) {
      throw ArgumentError.value(reason, 'reason', 'Expected one short line.');
    }
  }

  /// Decodes a [RefundPaymentRequest] from JSON.
  factory RefundPaymentRequest.fromJson(Map<String, Object?> json) =>
      RefundPaymentRequest(
        key: PaymentKey.fromJson(json['key']),
        paymentId: field(json, 'paymentId'),
        method: PaymentMethod.fromName(field(json, 'method')),
        amount: Money.fromJson(field(json, 'amount')),
        reason: field(json, 'reason'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'key': key.toJson(),
    'paymentId': paymentId,
    'method': method.name,
    'amount': amount.toJson(),
    'reason': reason,
  };
}
