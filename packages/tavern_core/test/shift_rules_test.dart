import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a shift name is one trimmed line of up to 40 characters', () {
    expect(normalizeShiftName(' Evening '), 'Evening');
    expect(normalizeShiftName('š' * 40), isNotNull);
    for (final input in ['', ' ', 'š' * 41, 'a\nb', '1\u202e2', '\u0000']) {
      expect(normalizeShiftName(input), isNull, reason: '${input.runes}');
    }
  });

  test('a week starts on Monday, also across a new year', () {
    final monday = DateTime.utc(2026, 12, 28);
    for (var day = 0; day < 7; day++) {
      expect(mondayOf(DateTime(2026, 12, 28 + day, 23, 59)), monday);
    }
    expect(mondayOf(DateTime(2027, 1, 4)), DateTime.utc(2027, 1, 4));
  });
}
