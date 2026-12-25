import 'dart:convert';

import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _sales = TillSalesDto(
  currencyCode: 'EUR',
  days: const [SalesDto(amount: 950, orders: 2), .none],
  hours: const [SalesDto(amount: 950, orders: 2)],
  articles: const [
    TillArticleSalesDto(
      articleId: '42',
      name: 'Beer',
      thousandths: 2500,
      amount: 950,
    ),
  ],
  payments: const [TillPaymentsDto(name: 'Cash', amount: 950)],
  inTavern: const SalesDto(amount: 380, orders: 1),
);

final _statistics = TillStatisticsDto(
  isConnected: true,
  problem: .unavailable,
  readAt: DateTime.utc(2030, 1, 3, 4),
  unreadDays: [DateTime.utc(2030, 1, 2)],
  incompleteDays: [DateTime.utc(2030)],
  currencies: [_sales],
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _names(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('what the till sold survives the trip', () {
    for (final statistics in [
      _statistics,
      TillStatisticsDto(isConnected: false),
    ]) {
      final sent = TillStatisticsDto.fromJson(_wire(statistics.toJson()));
      expect(sent, statistics);
      expect(sent.hashCode, statistics.hashCode);
    }
    expect(_statistics, isNot(TillStatisticsDto(isConnected: true)));
  });

  test('a request sends dates, whatever the time zone', () {
    final request = TillStatisticsRequest(
      firstDay: DateTime(2030, 3, 31, 5),
      lastDay: DateTime(2030, 4, 1, 5),
    );
    expect(request.toJson(), {
      'firstDay': '2030-03-31',
      'lastDay': '2030-04-01',
    });
    final sent = TillStatisticsRequest.fromJson(_wire(request.toJson()));
    expect(sent.firstDay, DateTime.utc(2030, 3, 31));
    expect(sent.lastDay, DateTime.utc(2030, 4));
  });

  test('refuses days that make no sense', () {
    for (final (first, last, field) in [
      ('2030-01-02', '2030-01-01', 'lastDay'),
      ('2030-01-01', '2030-02-01', 'lastDay'),
      ('2030-02-30', '2030-03-01', 'firstDay'),
      ('2030-01-01', null, 'lastDay'),
    ]) {
      expect(
        () => TillStatisticsRequest.fromJson({
          'firstDay': first,
          'lastDay': last,
        }),
        _names(field),
        reason: '$first to $last',
      );
    }
    TillStatisticsRequest.fromJson({
      'firstDay': '2030-01-01',
      'lastDay': '2030-01-31',
    });
  });

  test('damaged statistics name the field', () {
    for (final (field, value) in [
      ('isConnected', null),
      ('problem', 'bored'),
      ('readAt', '2030-01-01T00:00:00'),
      ('unreadDays', ['2030-02-30']),
      ('incompleteDays', null),
      ('currencies', null),
    ]) {
      expect(
        () =>
            TillStatisticsDto.fromJson({..._statistics.toJson(), field: value}),
        _names(field),
      );
    }
    for (final (field, value) in [
      ('currencyCode', 1),
      ('days', null),
      ('hours', [1]),
      ('articles', 'none'),
      ('payments', {'cash': 1}),
      ('inTavern', null),
    ]) {
      expect(
        () => TillSalesDto.fromJson({..._sales.toJson(), field: value}),
        _names(field),
      );
    }
  });

  test('needs a session', () => expect(getTillStatistics.requiresAuth, isTrue));
}
