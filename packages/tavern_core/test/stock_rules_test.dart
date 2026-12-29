import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a stock name is one trimmed line of up to 60 characters', () {
    expect(normalizeStockName(' Lager keg '), 'Lager keg');
    expect(normalizeStockName('š' * 60), isNotNull);
    for (final input in ['', ' ', 'š' * 61, 'a\nb', '\u0000']) {
      expect(normalizeStockName(input), isNull, reason: '${input.runes}');
    }
  });

  test('numbers have limits', () {
    for (final (check, smallest, biggest) in [
      (isStockCount, 0, maxStockCount),
      (isContainerSize, 1, maxContainerMl),
      (isStockUse, 1, maxStockUse),
    ]) {
      expect(check(smallest), isTrue);
      expect(check(biggest), isTrue);
      expect(check(smallest - 1), isFalse);
      expect(check(biggest + 1), isFalse);
    }
  });

  test('a venue wants more than the number for the warning', () {
    expect(isStockTarget(6, lowAt: 5), isTrue);
    expect(isStockTarget(5, lowAt: 5), isFalse);
    expect(isStockTarget(maxStockCount + 1, lowAt: 5), isFalse);
  });

  test('something is out only when no container is left either', () {
    expect(const StockLevel(inStock: 1).isOut, isFalse);
    expect(const StockLevel(inStock: 0).isOut, isTrue);
    expect(const StockLevel(inStock: -2).isOut, isTrue);
    expect(const StockLevel(inStock: 0, openMl: 1).isOut, isFalse);
    expect(const StockLevel(inStock: 1, openMl: -500).isOut, isFalse);
    expect(const StockLevel(inStock: 0, openMl: -500).isOut, isTrue);
  });
}
