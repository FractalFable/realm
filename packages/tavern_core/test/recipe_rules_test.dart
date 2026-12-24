import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a name and an amount are one trimmed line', () {
    expect(normalizeRecipeName(' Tomato soup '), 'Tomato soup');
    expect(normalizeRecipeName('š' * 120), isNotNull);
    expect(normalizeRecipeYield(' 4 portions '), '4 portions');
    expect(normalizeRecipeYield('š' * 60), isNotNull);
    for (final input in ['', ' ', 'š' * 121, 'a\nb', '1\u202e2', '\u0000']) {
      expect(normalizeRecipeName(input), isNull, reason: '${input.runes}');
      expect(normalizeRecipeYield(input), isNull, reason: '${input.runes}');
    }
    expect(normalizeRecipeYield('š' * 61), isNull);
  });

  test('lines lose their blank ones, tabs and spaces around them', () {
    const typed = ['200 g\tflour ', '', ' \t', ' 3 eggs\r'];
    const stored = ['200 g flour', '3 eggs'];
    expect(normalizeRecipeIngredients(typed), stored);
    expect(normalizeRecipeSteps(typed), stored);
  });

  test('there has to be an ingredient, but no step', () {
    for (final nothing in [
      const <String>[],
      ['', ' '],
    ]) {
      expect(normalizeRecipeIngredients(nothing), isNull);
      expect(normalizeRecipeSteps(nothing), isEmpty);
    }
  });

  test('there are only so many lines, and they are only so long', () {
    for (final (normalize, maxLines, maxLength) in [
      (normalizeRecipeIngredients, 60, 120),
      (normalizeRecipeSteps, 40, 500),
    ]) {
      final most = List.filled(maxLines, 'š' * maxLength);
      expect(normalize([...most, ' ']), most);
      expect(normalize([...most, 'salt']), isNull);
      expect(normalize(['x' * (maxLength + 1)]), isNull);
      expect(normalize(['salt', 'a\nb']), isNull);
      expect(normalize(['salt', '\u200b']), isNull);
    }
  });
}
