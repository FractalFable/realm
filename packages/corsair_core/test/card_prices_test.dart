import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final base = buildStarterCatalog().manifest;
  const json = {
    'source': 'A market, today.',
    'currency': '€',
    'cards': {'EX01-001': 153, 'EX01-002': 2},
  };

  CardPackManifest parse(Object? prices) =>
      CardPackManifest.parse(jsonEncode({...base.toJson(), 'prices': prices}));

  test('prices survive the wire and the merge with other packs', () {
    final pack = parse(json);
    final prices = CardPackManifest.fromJson(pack.toJson()).prices!;
    expect(prices.toJson(), json);
    expect(prices.centsOf('EX01-001'), 153);
    expect(prices.centsOf('EX01-003'), isNull);
    // Other artwork often costs a hundred times as much.
    expect(prices.centsOf('EX01-001_p1'), isNull);
    final merged = CardCatalog.merge([pack, buildEx02PackManifest()]);
    expect(merged.manifest.prices!.centsOf('EX01-002'), 2);
    expect(base.toJson(), isNot(contains('prices')));
  });

  test('a total counts copies and says how many have no price', () {
    final prices = CardPrices.fromJson(json);
    expect(prices.totalOf({'EX01-001': 4, 'EX01-002': 1, 'GONE-9': 3}), (
      cents: 614,
      unpriced: 3,
    ));
    expect(prices.totalOf(const {}), (cents: 0, unpriced: 0));
  });

  test('amounts are easy to read', () {
    final prices = CardPrices.fromJson(json);
    expect(prices.format(0), '€0.00');
    expect(prices.format(2), '€0.02');
    expect(prices.format(99999), '€999.99');
    expect(prices.format(123450), '€1,234.50');
    expect(prices.format(123456789), '€1,234,567.89');
  });

  test('prices that make no sense are refused', () {
    for (final (wrong, message) in [
      ({...json, 'source': ' '}, '"source"'),
      ({...json, 'currency': null}, '"currency"'),
      (
        {
          ...json,
          'cards': {'EX01-001': 1.5},
        },
        'whole number',
      ),
      (
        {
          ...json,
          'cards': {'EX01-001': 0},
        },
        'at least 1',
      ),
      ({...json, 'day': 'today'}, '"day"'),
    ]) {
      expect(
        () => parse(wrong),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
  });
}
