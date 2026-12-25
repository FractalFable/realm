import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('names and taglines are trimmed, visible, and not too long', () {
    for (final (normalize, length) in [
      (normalizeVenueName, maxVenueNameLength),
      (normalizeTagline, maxTaglineLength),
    ]) {
      expect(normalize('  Gostilna “Č” '), 'Gostilna “Č”');
      expect(normalize('🍺' * length), isNotNull);
      for (final bad in ['a' * (length + 1), '', ' ', '\u200b', 'a\nb']) {
        expect(normalize(bad), isNull, reason: bad);
      }
    }
  });

  test('colors are opaque', () {
    expect(isVenueColor(0xFF000000), isTrue);
    expect(isVenueColor(0xFFFFFFFF), isTrue);
    for (final bad in [-1, 0, 0xFEFFFFFF, 0x1FFFFFFFF]) {
      expect(isVenueColor(bad), isFalse, reason: '$bad');
    }
  });

  test('colors are typed as on the web', () {
    expect(parseVenueColor('#6b2d5C'), 0xFF6B2D5C);
    expect(parseVenueColor(' 00000a '), 0xFF00000A);
    for (final bad in [
      '',
      '#',
      '#fff',
      '#6B2D5',
      '#6B2D5CC',
      'red',
      '#6B2D5G',
    ]) {
      expect(parseVenueColor(bad), isNull, reason: bad);
    }
    for (final color in [0xFF6B2D5C, 0xFF00000A, 0xFFFFFFFF]) {
      expect(parseVenueColor(formatVenueColor(color)), color);
    }
  });
}
