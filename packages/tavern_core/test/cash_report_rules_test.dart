import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('names every scope, and refuses others', () {
    for (final scope in CashReportScope.values) {
      expect(CashReportScope.fromName(scope.name), scope);
    }
    expect(() => CashReportScope.fromName('some'), throwsArgumentError);
  });

  test('a note is one short line', () {
    expect(normalizeCashReportNote(' Paid the baker '), 'Paid the baker');
    expect(normalizeCashReportNote('  '), isNull);
    expect(normalizeCashReportNote('a\nb'), isNull);
    expect(normalizeCashReportNote('a' * 200), hasLength(200));
    expect(normalizeCashReportNote('a' * 201), isNull);
  });

  test('knows the notes and coins of the euro only', () {
    final pieces = cashPieces('EUR');
    expect(pieces, hasLength(15));
    expect(pieces, [...pieces]..sort((a, b) => b - a));
    expect(cashPieces('CHF'), isEmpty);
  });

  test('cash is never negative, and stays exact in a browser', () {
    bool isCash(int units) =>
        isCashAmount(Money(minorUnits: units, currencyCode: 'EUR'));
    expect(isCash(-1), isFalse);
    expect(isCash(0), isTrue);
    expect(isCash(100000000000000), isTrue);
    expect(isCash(100000000000001), isFalse);
  });
}
