import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

LocalizedText _en(String text) => LocalizedText({'en': text, 'sl': 'Pivo'});

void main() {
  test('names are one visible line of limited length', () {
    for (final good in ['Lager 0.5 l', 'Žganje “č”', '🍺', 'a' * 120]) {
      expect(isMenuName(_en(good)), isTrue, reason: good);
    }
    for (final bad in [
      'a' * 121,
      'a\nb',
      'a\u0000',
      'a\u2028b',
      '\u200b',
      'a\ud800',
    ]) {
      expect(isMenuName(_en(bad)), isFalse, reason: bad);
    }
  });

  test('descriptions are longer, and can have line breaks', () {
    expect(isMenuDescription(_en('a\n🍺')), isTrue);
    expect(isMenuDescription(_en('a' * 1000)), isTrue);
    for (final bad in ['a' * 1001, 'a\u0000', 'a\tb', '\u200b', 'a\ud800']) {
      expect(isMenuDescription(_en(bad)), isFalse, reason: bad);
    }
  });

  test('prices are not negative and not absurd', () {
    expect([0, maxPriceMinorUnits].every(isMenuPrice), isTrue);
    expect([-1, maxPriceMinorUnits + 1].any(isMenuPrice), isFalse);
  });
}
