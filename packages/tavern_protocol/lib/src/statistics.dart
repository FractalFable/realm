import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Asks for the sales of some days in a row.
@immutable
class SalesStatisticsRequest(List<DateTime> dayStarts) {
  this {
    if (this.dayStarts.length < 2 || this.dayStarts.length > maxDays + 1) {
      throw ArgumentError('Expected 1 to $maxDays days.', 'dayStarts');
    }
    for (var i = 1; i < this.dayStarts.length; i++) {
      final length = this.dayStarts[i].difference(this.dayStarts[i - 1]);
      if (length < const Duration(hours: 20) ||
          length > const Duration(hours: 28)) {
        throw ArgumentError('Expected about 24 hours a day.', 'dayStarts');
      }
    }
  }

  /// Decodes a [SalesStatisticsRequest] from JSON.
  factory SalesStatisticsRequest.fromJson(Map<String, Object?> json) =>
      SalesStatisticsRequest(listField(json, 'dayStarts', _utc));

  /// The most days that one request can ask for.
  static const maxDays = 31;

  /// When each day starts, and at the end when the last one is over.
  ///
  /// The app works these out, because only it knows the time zone. A day does
  /// not have to start at midnight, and with a clock change in it, it has 23 or
  /// 25 hours.
  final List<DateTime> dayStarts = List.unmodifiable([
    for (final time in dayStarts) time.toUtc(),
  ]);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'dayStarts': [for (final time in dayStarts) time.toIso8601String()],
  };
}

/// What the venue sold during the days of a [SalesStatisticsRequest].
@immutable
class SalesStatisticsDto(List<CurrencySalesDto> currencies) {
  /// Decodes a [SalesStatisticsDto] from JSON.
  factory SalesStatisticsDto.fromJson(Map<String, Object?> json) =>
      SalesStatisticsDto(
        listField(json, 'currencies', CurrencySalesDto.fromJson),
      );

  /// One for each currency that was used, by its code. Nearly always there is
  /// one, or none if nothing was sold or paid.
  final List<CurrencySalesDto> currencies = List.unmodifiable(currencies);

  /// Serializes these statistics to JSON.
  Map<String, Object?> toJson() => {
    'currencies': [for (final sales in currencies) sales.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SalesStatisticsDto && listEquals(other.currencies, currencies);

  @override
  int get hashCode => Object.hashAll(currencies);
}

/// What was sold and paid in one currency. All amounts are in its minor units.
///
/// Sales are what guests ordered, at the time of the order, without what was
/// cancelled. Payments count when staff took them, and refunds when staff gave
/// the money back, so these can differ.
@immutable
class CurrencySalesDto({
  required final String currencyCode,
  required List<SalesDto> days,
  required List<SalesDto> hours,
  required List<ItemSalesDto> items,
  required Map<PaymentMethod, int> payments,
  Map<PaymentMethod, int> refunds = const {},
}) {
  /// Decodes a [CurrencySalesDto] from JSON.
  factory CurrencySalesDto.fromJson(Map<String, Object?> json) =>
      CurrencySalesDto(
        currencyCode: field(json, 'currencyCode'),
        days: listField(json, 'days', SalesDto.fromJson),
        hours: listField(json, 'hours', SalesDto.fromJson),
        items: listField(json, 'items', ItemSalesDto.fromJson),
        payments: _amounts('payments', field(json, 'payments')),
        // An older server does not say.
        refunds: _amounts('refunds', field(json, 'refunds') ?? const {}),
      );

  static Map<PaymentMethod, int> _amounts(
    String name,
    Map<String, Object?> json,
  ) => {
    for (final MapEntry(:key, :value) in json.entries)
      .fromName(key): switch (value) {
        final int amount => amount,
        _ => throw ArgumentError.value(value, name, 'Expected int.'),
      },
  };

  /// One for each day, in order, also if nothing was sold.
  final List<SalesDto> days = List.unmodifiable(days);

  /// All days together by hour: first the hour in which the days start, and 24
  /// in all.
  final List<SalesDto> hours = List.unmodifiable(hours);

  /// The items that brought in the most, best first.
  final List<ItemSalesDto> items = List.unmodifiable(items);

  /// What was paid, by how. Without what nobody used. [refunds] are not taken
  /// off.
  final Map<PaymentMethod, int> payments = Map.unmodifiable(payments);

  /// What guests got back, by how. The amounts are positive.
  final Map<PaymentMethod, int> refunds = Map.unmodifiable(refunds);

  /// Serializes these sales to JSON.
  Map<String, Object?> toJson() => {
    'currencyCode': currencyCode,
    'days': [for (final day in days) day.toJson()],
    'hours': [for (final hour in hours) hour.toJson()],
    'items': [for (final item in items) item.toJson()],
    'payments': {
      for (final MapEntry(:key, :value) in payments.entries) key.name: value,
    },
    'refunds': {
      for (final MapEntry(:key, :value) in refunds.entries) key.name: value,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is CurrencySalesDto &&
      other.currencyCode == currencyCode &&
      listEquals(other.days, days) &&
      listEquals(other.hours, hours) &&
      listEquals(other.items, items) &&
      other.payments.length == payments.length &&
      payments.entries.every((e) => other.payments[e.key] == e.value) &&
      other.refunds.length == refunds.length &&
      refunds.entries.every((e) => other.refunds[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    currencyCode,
    Object.hashAll(days),
    Object.hashAll(hours),
    Object.hashAll(items),
    Object.hashAllUnordered(payments.values),
    Object.hashAllUnordered(refunds.values),
  );
}

/// What was sold during some time.
@immutable
class const SalesDto({
  /// In minor units.
  required final int amount,

  /// How many orders that was.
  required final int orders,
}) {
  /// Decodes a [SalesDto] from JSON.
  factory SalesDto.fromJson(Map<String, Object?> json) =>
      SalesDto(amount: field(json, 'amount'), orders: field(json, 'orders'));

  /// Nothing.
  static const none = SalesDto(amount: 0, orders: 0);

  /// Adds up two times.
  SalesDto operator +(SalesDto other) =>
      SalesDto(amount: amount + other.amount, orders: orders + other.orders);

  /// Serializes these sales to JSON.
  Map<String, Object?> toJson() => {'amount': amount, 'orders': orders};

  @override
  bool operator ==(Object other) =>
      other is SalesDto && other.amount == amount && other.orders == orders;

  @override
  int get hashCode => Object.hash(amount, orders);

  @override
  String toString() => 'SalesDto(${toJson()})';
}

/// How well one item on the menu sold.
@immutable
class const ItemSalesDto({
  required final String itemId,

  /// What it was called when it was last ordered.
  required final LocalizedText name,
  required final int quantity,

  /// In minor units.
  required final int amount,
}) {
  /// Decodes an [ItemSalesDto] from JSON.
  factory ItemSalesDto.fromJson(Map<String, Object?> json) => ItemSalesDto(
    itemId: field(json, 'itemId'),
    name: LocalizedText.fromJson(field(json, 'name')),
    quantity: field(json, 'quantity'),
    amount: field(json, 'amount'),
  );

  /// Serializes this item to JSON.
  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'name': name.toJson(),
    'quantity': quantity,
    'amount': amount,
  };

  @override
  bool operator ==(Object other) =>
      other is ItemSalesDto &&
      other.itemId == itemId &&
      other.name == name &&
      other.quantity == quantity &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(itemId, name, quantity, amount);

  @override
  String toString() => 'ItemSalesDto(${toJson()})';
}

DateTime _utc(String text) => switch (DateTime.tryParse(text)) {
  final time? when time.isUtc => time,
  _ => throw ArgumentError.value(text, 'dayStarts', 'Expected UTC.'),
};
