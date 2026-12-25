import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'statistics.dart';

/// Asks for what the venue's till sold on some days in a row.
///
/// These are dates in the till's time zone, from midnight to midnight, because
/// the till adds up whole days only.
@immutable
class TillStatisticsRequest({
  required DateTime firstDay,
  required DateTime lastDay,
}) {
  this {
    final days = this.lastDay.difference(this.firstDay).inDays + 1;
    if (days < 1 || days > SalesStatisticsRequest.maxDays) {
      throw ArgumentError(
        'Expected 1 to ${SalesStatisticsRequest.maxDays} days.',
        'lastDay',
      );
    }
  }

  /// Decodes a [TillStatisticsRequest] from JSON.
  factory TillStatisticsRequest.fromJson(Map<String, Object?> json) =>
      TillStatisticsRequest(
        firstDay: dateField(json, 'firstDay'),
        lastDay: dateField(json, 'lastDay'),
      );

  /// The first date, as midnight UTC.
  final DateTime firstDay = _dateOf(firstDay);

  /// The last date, as midnight UTC. It can be the same.
  final DateTime lastDay = _dateOf(lastDay);

  static DateTime _dateOf(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'firstDay': dateText(firstDay),
    'lastDay': dateText(lastDay),
  };
}

/// What the venue's till sold during the days of a [TillStatisticsRequest], and
/// whether Tavern has all of it.
@immutable
class TillStatisticsDto({
  /// Whether the venue has a key for a till.
  required final bool isConnected,

  /// What was wrong when the server last asked the till for something, or
  /// `null` if nothing is known to be.
  final ServiceProblem? problem,
  DateTime? readAt,
  List<DateTime> unreadDays = const [],
  List<DateTime> incompleteDays = const [],
  List<TillSalesDto> currencies = const [],
}) {
  /// Decodes a [TillStatisticsDto] from JSON.
  factory TillStatisticsDto.fromJson(Map<String, Object?> json) =>
      TillStatisticsDto(
        isConnected: field(json, 'isConnected'),
        problem: switch (field<String?>(json, 'problem')) {
          null => null,
          final name => ServiceProblem.fromName(name),
        },
        readAt: switch (field<String?>(json, 'readAt')) {
          null => null,
          final text => switch (DateTime.tryParse(text)) {
            final time? when time.isUtc => time,
            _ => throw ArgumentError.value(text, 'readAt', 'Expected UTC.'),
          },
        },
        unreadDays: _dates(json, 'unreadDays'),
        incompleteDays: _dates(json, 'incompleteDays'),
        currencies: listField(json, 'currencies', TillSalesDto.fromJson),
      );

  static List<DateTime> _dates(Map<String, Object?> json, String key) =>
      listField<String, DateTime>(
        json,
        key,
        (day) => dateField({key: day}, key),
      );

  /// When the server last read a day from the till, in UTC, whichever day that
  /// was. `null` before the first.
  final DateTime? readAt = readAt?.toUtc();

  /// Those of the days that are over, but were not read. As midnight UTC,
  /// earliest first. Empty without a till.
  final List<DateTime> unreadDays = List.unmodifiable(unreadDays);

  /// The days that were read, but for which the till had no sales, or could not
  /// say everything about them. It was not ready, or the venue was closed. As
  /// midnight UTC, earliest first.
  final List<DateTime> incompleteDays = List.unmodifiable(incompleteDays);

  /// One for each currency, by its code. Empty if the till sold nothing.
  final List<TillSalesDto> currencies = List.unmodifiable(currencies);

  /// Serializes these statistics to JSON.
  Map<String, Object?> toJson() => {
    'isConnected': isConnected,
    'problem': problem?.name,
    'readAt': readAt?.toIso8601String(),
    'unreadDays': [for (final day in unreadDays) dateText(day)],
    'incompleteDays': [for (final day in incompleteDays) dateText(day)],
    'currencies': [for (final sales in currencies) sales.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TillStatisticsDto &&
      other.isConnected == isConnected &&
      other.problem == problem &&
      other.readAt == readAt &&
      listEquals(other.unreadDays, unreadDays) &&
      listEquals(other.incompleteDays, incompleteDays) &&
      listEquals(other.currencies, currencies);

  @override
  int get hashCode => Object.hash(
    isConnected,
    problem,
    readAt,
    Object.hashAll(unreadDays),
    Object.hashAll(incompleteDays),
    Object.hashAll(currencies),
  );
}

/// What the till sold in one currency. All amounts are in its minor units, with
/// tax, and below zero if more was cancelled than sold.
///
/// This is everything that went through the till, so [inTavern] is a part of it.
/// Never add it to Tavern's own sales.
@immutable
class TillSalesDto({
  required final String currencyCode,
  required List<SalesDto> days,
  required List<SalesDto> hours,
  required List<TillArticleSalesDto> articles,
  required List<TillPaymentsDto> payments,

  /// The part that is from Tavern's own bills: their receipts, on the days when
  /// the till got them, less what staff have cancelled or given back for them in
  /// the till. Below zero if that was more.
  required final SalesDto inTavern,
}) {
  /// Decodes a [TillSalesDto] from JSON.
  factory TillSalesDto.fromJson(Map<String, Object?> json) => TillSalesDto(
    currencyCode: field(json, 'currencyCode'),
    days: listField(json, 'days', SalesDto.fromJson),
    hours: listField(json, 'hours', SalesDto.fromJson),
    articles: listField(json, 'articles', TillArticleSalesDto.fromJson),
    payments: listField(json, 'payments', TillPaymentsDto.fromJson),
    inTavern: SalesDto.fromJson(field(json, 'inTavern')),
  );

  /// One for each day, in order, with receipts for orders.
  final List<SalesDto> days = List.unmodifiable(days);

  /// All days together by hour, from midnight, 24 in all.
  final List<SalesDto> hours = List.unmodifiable(hours);

  /// What brought in the most, best first.
  final List<TillArticleSalesDto> articles = List.unmodifiable(articles);

  /// What was paid in each way, most first.
  final List<TillPaymentsDto> payments = List.unmodifiable(payments);

  /// Serializes these sales to JSON.
  Map<String, Object?> toJson() => {
    'currencyCode': currencyCode,
    'days': [for (final day in days) day.toJson()],
    'hours': [for (final hour in hours) hour.toJson()],
    'articles': [for (final article in articles) article.toJson()],
    'payments': [for (final payment in payments) payment.toJson()],
    'inTavern': inTavern.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is TillSalesDto &&
      other.currencyCode == currencyCode &&
      listEquals(other.days, days) &&
      listEquals(other.hours, hours) &&
      listEquals(other.articles, articles) &&
      listEquals(other.payments, payments) &&
      other.inTavern == inTavern;

  @override
  int get hashCode => Object.hash(
    currencyCode,
    Object.hashAll(days),
    Object.hashAll(hours),
    Object.hashAll(articles),
    Object.hashAll(payments),
    inTavern,
  );
}

/// How well one of the till's articles sold.
@immutable
class const TillArticleSalesDto({
  required final String articleId,

  /// What the till calls it.
  required final String name,

  /// In thousandths, because some things are sold by weight.
  required final int thousandths,

  /// In minor units.
  required final int amount,
}) {
  /// Decodes a [TillArticleSalesDto] from JSON.
  factory TillArticleSalesDto.fromJson(Map<String, Object?> json) =>
      TillArticleSalesDto(
        articleId: field(json, 'articleId'),
        name: field(json, 'name'),
        thousandths: field(json, 'thousandths'),
        amount: field(json, 'amount'),
      );

  /// Serializes this article to JSON.
  Map<String, Object?> toJson() => {
    'articleId': articleId,
    'name': name,
    'thousandths': thousandths,
    'amount': amount,
  };

  @override
  bool operator ==(Object other) =>
      other is TillArticleSalesDto &&
      other.articleId == articleId &&
      other.name == name &&
      other.thousandths == thousandths &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(articleId, name, thousandths, amount);

  @override
  String toString() => 'TillArticleSalesDto(${toJson()})';
}

/// What was paid at the till in one way.
@immutable
class const TillPaymentsDto({
  /// What the till calls this way to pay.
  required final String name,

  /// In minor units.
  required final int amount,
}) {
  /// Decodes a [TillPaymentsDto] from JSON.
  factory TillPaymentsDto.fromJson(Map<String, Object?> json) =>
      TillPaymentsDto(name: field(json, 'name'), amount: field(json, 'amount'));

  /// Serializes these payments to JSON.
  Map<String, Object?> toJson() => {'name': name, 'amount': amount};

  @override
  bool operator ==(Object other) =>
      other is TillPaymentsDto && other.name == name && other.amount == amount;

  @override
  int get hashCode => Object.hash(name, amount);

  @override
  String toString() => 'TillPaymentsDto($name, $amount)';
}
