import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

DiscountBillRequest _request({
  int percentOff = 10,
  List<BillLine> lines = const [
    (orderId: 'a', position: 0),
    (orderId: 'a', position: 2),
  ],
}) => DiscountBillRequest(
  billId: 'bill',
  lines: lines,
  percentOff: percentOff,
  seenTotal: Money(minorUnits: 500, currencyCode: 'EUR'),
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('survives the wire', () {
    for (final percentOff in [0, 100]) {
      final sent = _request(percentOff: percentOff);
      final copy = DiscountBillRequest.fromJson(_wire(sent.toJson()));
      expect(copy.lines, sent.lines);
      expect(
        (copy.billId, copy.percentOff, copy.seenTotal),
        (sent.billId, percentOff, sent.seenTotal),
      );
    }
  });

  test('refuses what makes no sense', () {
    final json = _request().toJson();
    const line = {'orderId': 'a', 'position': 0};
    for (final (field, value, name) in [
      ('percentOff', -1, 'percentOff'),
      ('percentOff', 101, 'percentOff'),
      ('lines', const <Object>[], 'lines'),
      ('lines', const [line, line], 'lines'),
      (
        'lines',
        const [
          {'orderId': 'a', 'position': -1},
        ],
        'position',
      ),
    ]) {
      expect(
        () => DiscountBillRequest.fromJson(_wire({...json, field: value})),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name)),
        reason: '$field: $value',
      );
    }
  });

  test('an order says how much is off', () {
    final before = OrderLineDto(
      name: LocalizedText(const {'en': 'Beer'}),
      quantity: 1,
      unitPrice: Money(minorUnits: 80, currencyCode: 'EUR'),
      fullPrice: Money(minorUnits: 100, currencyCode: 'EUR'), // Happy hour.
    );
    final line = before.withPercentOff(20).withPercentOff(10);
    expect((line.unitPrice.minorUnits, line.fullPrice), (72, before.fullPrice));
    expect(line.orderedPrice, before.unitPrice);
    expect(line.withPercentOff(0), before);
    final copy = OrderLineDto.fromJson(_wire(line.toJson()));
    expect(copy, line);
    expect(copy.hashCode, line.hashCode);
    expect(copy.percentOff, 10);
  });
}
