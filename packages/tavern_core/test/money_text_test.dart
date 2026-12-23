import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('reads what people type, in the smallest unit of the currency', () {
    for (final (text, currency, minorUnits) in [
      ('3.80', 'EUR', 380),
      (' 3,8 ', 'EUR', 380),
      ('3', 'EUR', 300),
      ('0,05', 'EUR', 5),
      ('1200', 'JPY', 1200),
      ('1.200', 'KWD', 1200),
    ]) {
      final money = Money.tryParse(text, currencyCode: currency);
      expect(money?.minorUnits, minorUnits, reason: '$text $currency');
    }
  });

  test('knows the currencies that people pay with', () {
    expect(['EUR', 'USD', 'JPY', 'RSD'].every(Money.isCurrency), isTrue);
    expect(['EUE', 'eur', '', 'XXX', 'HRK'].any(Money.isCurrency), isFalse);
  });

  test('refuses what could mean something else', () {
    for (final text in [
      ...['', ' ', '-1', '1.200', '1.200,50', '3.', '.5', '3 €', '1e3'],
      '12345678901',
    ]) {
      expect(Money.tryParse(text, currencyCode: 'EUR'), isNull, reason: text);
    }
    expect(Money.tryParse('3.8', currencyCode: 'JPY'), isNull);
  });

  test('writes amounts that it can read again', () {
    for (final (minorUnits, currency, text) in [
      (380, 'EUR', '3.80'),
      (5, 'EUR', '0.05'),
      (0, 'EUR', '0.00'),
      (1200, 'JPY', '1200'),
      (1200, 'KWD', '1.200'),
    ]) {
      final money = Money(minorUnits: minorUnits, currencyCode: currency);
      expect(money.decimalText, text);
      expect(Money.tryParse(text, currencyCode: currency), money);
    }
    expect(Money(minorUnits: -5, currencyCode: 'EUR').decimalText, '-0.05');
  });
}
