import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a table name is one trimmed line of up to 40 characters', () {
    expect(normalizeTableName(' 12 '), '12');
    expect(normalizeTableName('š' * 40), isNotNull);
    for (final input in ['', ' ', 'š' * 41, 'a\nb', '1\u202e2', '\u0000']) {
      expect(normalizeTableName(input), isNull, reason: '${input.runes}');
    }
  });
}
