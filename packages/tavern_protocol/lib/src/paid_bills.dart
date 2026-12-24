import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'bills.dart';
import 'json_fields.dart';
import 'tables.dart';

/// A bill that guests have paid in full.
@immutable
class PaidBillDto({
  required final String id,

  /// The table as it was called when the guests ordered.
  required final GuestTableDto table,
  required final DateTime closedAt,

  /// What the guests paid.
  required final Money total,
  required List<PaymentDto> payments,
}) {
  /// Decodes a [PaidBillDto] from JSON.
  factory PaidBillDto.fromJson(Map<String, Object?> json) => PaidBillDto(
    id: field(json, 'id'),
    table: GuestTableDto.fromJson(field(json, 'table')),
    closedAt:
        DateTime.tryParse(field(json, 'closedAt')) ??
        (throw ArgumentError.value(
          json['closedAt'],
          'closedAt',
          'Expected a time.',
        )),
    total: Money.fromJson(field(json, 'total')),
    payments: listField(json, 'payments', PaymentDto.fromJson),
  );

  /// Oldest first.
  final List<PaymentDto> payments = List.unmodifiable(payments);

  /// Serializes this bill to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'table': table.toJson(),
    'closedAt': closedAt.toUtc().toIso8601String(),
    'total': total.toJson(),
    'payments': [for (final payment in payments) payment.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is PaidBillDto &&
      other.id == id &&
      other.table == table &&
      other.closedAt.isAtSameMomentAs(closedAt) &&
      other.total == total &&
      listEquals(other.payments, payments);

  @override
  int get hashCode => Object.hash(id, table, total, Object.hashAll(payments));

  @override
  String toString() => 'PaidBillDto($id, $total)';
}

/// Some paid bills, the newest first.
@immutable
class PaidBillsDto({
  required List<PaidBillDto> bills,

  /// Whether there are older ones than these.
  required final bool hasMore,
}) {
  /// Decodes a [PaidBillsDto] from JSON.
  factory PaidBillsDto.fromJson(Map<String, Object?> json) => PaidBillsDto(
    bills: listField(json, 'bills', PaidBillDto.fromJson),
    hasMore: field(json, 'hasMore'),
  );

  /// The one that was closed last comes first.
  final List<PaidBillDto> bills = List.unmodifiable(bills);

  /// Serializes these bills to JSON.
  Map<String, Object?> toJson() => {
    'bills': [for (final bill in bills) bill.toJson()],
    'hasMore': hasMore,
  };

  @override
  bool operator ==(Object other) =>
      other is PaidBillsDto &&
      listEquals(other.bills, bills) &&
      other.hasMore == hasMore;

  @override
  int get hashCode => Object.hash(Object.hashAll(bills), hasMore);
}

/// Asks for paid bills.
@immutable
class const PaidBillsRequest({
  /// The id of the last bill that is already there, or `null` for the newest.
  /// If that bill is open again, there is nothing older than it.
  final String? after,
}) {
  /// Decodes a [PaidBillsRequest] from JSON.
  factory PaidBillsRequest.fromJson(Map<String, Object?> json) =>
      PaidBillsRequest(after: field(json, 'after'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'after': ?after};
}
