import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('guests can pick no more options than there are', () {
    for (final (min, max, options, isRange) in [
      (0, 1, 1, true),
      (1, 1, 3, true),
      (2, 3, 3, true),
      (0, 30, 30, true),
      (-1, 1, 1, false),
      (0, 0, 1, false),
      (2, 1, 3, false),
      (1, 2, 1, false),
      (0, 1, 31, false),
    ]) {
      expect(
        isChoiceRange(min: min, max: max, options: options),
        isRange,
        reason: '$min to $max of $options',
      );
    }
  });
}
