import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a name is trimmed, and has to be there', () {
    expect(normalizeDisplayName('  Ana Novak '), 'Ana Novak');
    expect(normalizeDisplayName('Žan'), 'Žan');
    for (final input in [
      '',
      '  ',
      '\u00a0',
      '\u200b',
      '\u200c\u200d',
      '\u3164',
      '\u2800',
    ]) {
      expect(normalizeDisplayName(input), isNull, reason: '${input.runes}');
    }
  });

  test('a name has no characters that mislead', () {
    for (final code in const [
      ...[0, 10, 0x7f, 0x85, 0x9b, 0xad, 0x61c, 0x200b, 0x200e, 0x200f],
      ...[0x2028, 0x202e, 0x2060, 0x2066, 0x3164, 0xfeff],
    ]) {
      final input = 'Ana${String.fromCharCode(code)}Novak';
      expect(normalizeDisplayName(input), isNull, reason: '$code');
    }
    expect(normalizeDisplayName('می\u200cخواهم'), isNotNull);
  });

  test('a name has up to 80 characters', () {
    expect(normalizeDisplayName('🍺' * 80), isNotNull);
    expect(normalizeDisplayName('a' * 81), isNull);
  });
}
