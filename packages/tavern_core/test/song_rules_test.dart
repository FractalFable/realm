import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a title or an artist is one visible line', () {
    expect(normalizeSongText('  Example Song 🎵 '), 'Example Song 🎵');
    expect(normalizeSongText('🎵' * 80), '🎵' * 80);
    final half = String.fromCharCode(0xd83c);
    for (final bad in ['', '  ', 'x' * 81, 'a\nb', 'a\u202eb', 'a$half']) {
      expect(normalizeSongText(bad), isNull);
    }
  });

  test('finds a status by its name', () {
    for (final status in SongRequestStatus.values) {
      expect(SongRequestStatus.fromName(status.name), status);
    }
    for (final bad in ['', 'Waiting', 'skipped']) {
      expect(() => SongRequestStatus.fromName(bad), throwsArgumentError);
    }
  });
}
