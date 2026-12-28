import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _sales = CurrencySalesDto(
  currencyCode: 'EUR',
  days: const [SalesDto(amount: 760, orders: 1), .none],
  hours: const [SalesDto(amount: 760, orders: 1)],
  items: [
    ItemSalesDto(
      itemId: 'beer',
      name: LocalizedText(const {'en': 'Beer', 'sl': 'Pivo'}),
      quantity: 2,
      amount: 760,
    ),
  ],
  payments: const {.cash: 260, .card: 500},
  refunds: const {.cash: 10},
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('statistics survive the trip', () {
    final statistics = SalesStatisticsDto([_sales]);
    final sent = SalesStatisticsDto.fromJson(_wire(statistics.toJson()));
    expect(sent, statistics);
    expect(sent.hashCode, statistics.hashCode);
    expect(
      CurrencySalesDto.fromJson({
        ..._sales.toJson(),
        'payments': {'cash': 760},
      }),
      isNot(_sales),
    );
    final old = _wire(_sales.toJson())..remove('refunds');
    final fromOld = CurrencySalesDto.fromJson(old);
    expect(fromOld.refunds, isEmpty);
    expect(fromOld, isNot(_sales));
  });

  test('an export survives the trip, and says what is damaged', () {
    final day = DaySalesDto(
      sales: _sales.days.first,
      payments: _sales.payments,
      refunds: _sales.refunds,
    );
    final export = SalesExportDto([
      CurrencySalesExportDto(
        currencyCode: 'EUR',
        days: [
          day,
          DaySalesDto(sales: .none, payments: const {}, refunds: const {}),
        ],
        items: _sales.items,
      ),
    ]);
    final sent = SalesExportDto.fromJson(_wire(export.toJson()));
    expect(sent, export);
    expect(sent.hashCode, export.hashCode);
    for (final (field, value) in [
      ('sales', null),
      ('payments', {'cash': '260'}),
      ('refunds', null),
    ]) {
      expect(
        () => DaySalesDto.fromJson({...day.toJson(), field: value}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
    expect(getSalesExport.requiresAuth, isTrue);
    expect(getCashReportExport.requiresAuth, isTrue);
  });

  test('a request sends its days in UTC', () {
    // The clocks go forward during the first day.
    final starts = [
      DateTime.utc(2030, 3, 30, 4),
      DateTime.utc(2030, 3, 31, 3),
      DateTime.utc(2030, 4, 1, 3),
    ];
    final request = SalesStatisticsRequest([
      for (final start in starts) start.toLocal(),
    ]);
    expect(
      SalesStatisticsRequest.fromJson(_wire(request.toJson())).dayStarts,
      starts,
    );
  });

  test('refuses days that make no sense', () {
    String day(int n) => DateTime.utc(2030, 1, n).toIso8601String();
    for (final dayStarts in <Object?>[
      null,
      <String>[],
      [day(1)],
      [day(2), day(1)],
      [day(1), day(1)],
      [day(1), day(3)],
      ['2030-01-01T00:00:00', '2030-01-02T00:00:00'],
      ['soon', day(1)],
      [1, 2],
      [for (var n = 1; n <= SalesStatisticsRequest.maxDays + 2; n++) day(n)],
    ]) {
      expect(
        () => SalesStatisticsRequest.fromJson({'dayStarts': dayStarts}),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'dayStarts'),
        ),
        reason: '$dayStarts',
      );
    }
  });

  test('damaged statistics name the field', () {
    for (final (field, value) in [
      ('currencyCode', null),
      ('days', null),
      ('hours', [1]),
      ('items', 'none'),
      ('payments', {'cash': '260'}),
      ('refunds', {'cash': '10'}),
    ]) {
      expect(
        () => CurrencySalesDto.fromJson({..._sales.toJson(), field: value}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
    expect(
      () => CurrencySalesDto.fromJson({
        ..._sales.toJson(),
        'payments': {'shells': 1},
      }),
      throwsArgumentError,
    );
  });

  test(
    'needs a session',
    () => expect(getSalesStatistics.requiresAuth, isTrue),
  );
}
