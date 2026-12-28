import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'payment_amounts.dart';
import 'statistics.dart';

/// What the venue sold during the days of a [SalesStatisticsRequest], in all
/// the detail that an accountant needs. It counts as [SalesStatisticsDto] does,
/// so the sums are the same.
@immutable
class SalesExportDto(List<CurrencySalesExportDto> currencies) {
  /// Decodes a [SalesExportDto] from JSON.
  factory SalesExportDto.fromJson(Map<String, Object?> json) => SalesExportDto(
    listField(json, 'currencies', CurrencySalesExportDto.fromJson),
  );

  /// One for each currency that was used, by its code, or none if nothing was
  /// sold or paid.
  final List<CurrencySalesExportDto> currencies = List.unmodifiable(currencies);

  /// Serializes this export to JSON.
  Map<String, Object?> toJson() => {
    'currencies': [for (final sales in currencies) sales.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SalesExportDto && listEquals(other.currencies, currencies);

  @override
  int get hashCode => Object.hashAll(currencies);

  @override
  String toString() => 'SalesExportDto(${toJson()})';
}

/// What was sold and paid in one currency.
@immutable
class CurrencySalesExportDto({
  required final String currencyCode,
  required List<DaySalesDto> days,
  required List<ItemSalesDto> items,
}) {
  /// Decodes a [CurrencySalesExportDto] from JSON.
  factory CurrencySalesExportDto.fromJson(Map<String, Object?> json) =>
      CurrencySalesExportDto(
        currencyCode: field(json, 'currencyCode'),
        days: listField(json, 'days', DaySalesDto.fromJson),
        items: listField(json, 'items', ItemSalesDto.fromJson),
      );

  /// One for each day, in order, also if nothing happened.
  final List<DaySalesDto> days = List.unmodifiable(days);

  /// Every item that was sold, the one that brought in the most first.
  final List<ItemSalesDto> items = List.unmodifiable(items);

  /// Serializes these sales to JSON.
  Map<String, Object?> toJson() => {
    'currencyCode': currencyCode,
    'days': [for (final day in days) day.toJson()],
    'items': [for (final item in items) item.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is CurrencySalesExportDto &&
      other.currencyCode == currencyCode &&
      listEquals(other.days, days) &&
      listEquals(other.items, items);

  @override
  int get hashCode =>
      Object.hash(currencyCode, Object.hashAll(days), Object.hashAll(items));
}

/// What was sold, paid, and given back on one day. All amounts are in minor
/// units.
@immutable
class DaySalesDto({
  required final SalesDto sales,
  required Map<PaymentMethod, int> payments,
  required Map<PaymentMethod, int> refunds,
}) {
  /// Decodes a [DaySalesDto] from JSON.
  factory DaySalesDto.fromJson(Map<String, Object?> json) => DaySalesDto(
    sales: SalesDto.fromJson(field(json, 'sales')),
    payments: paymentAmountsFromJson('payments', field(json, 'payments')),
    refunds: paymentAmountsFromJson('refunds', field(json, 'refunds')),
  );

  /// What was paid, by how. Without what nobody used. [refunds] are not taken
  /// off.
  final Map<PaymentMethod, int> payments = Map.unmodifiable(payments);

  /// What guests got back, by how. The amounts are positive.
  final Map<PaymentMethod, int> refunds = Map.unmodifiable(refunds);

  /// Serializes this day to JSON.
  Map<String, Object?> toJson() => {
    'sales': sales.toJson(),
    'payments': paymentAmountsToJson(payments),
    'refunds': paymentAmountsToJson(refunds),
  };

  @override
  bool operator ==(Object other) =>
      other is DaySalesDto &&
      other.sales == sales &&
      paymentAmountsEqual(other.payments, payments) &&
      paymentAmountsEqual(other.refunds, refunds);

  @override
  int get hashCode => sales.hashCode;

  @override
  String toString() => 'DaySalesDto(${toJson()})';
}
