import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('a handle can have letters of any language', () {
    for (final handle in [
      ...['Ana', ' Ana-1_x ', 'Špela', 'S\u030cpela', 'Đorđe Žižić', 'Łukasz'],
      ...['Zoë', 'Nguyễn', 'Борис', 'Ελένη', 'さくら', '김민준', '𠮷野家'],
      ...['नमस्ते', 'สวัสดี', 'مريم', '١٢٣', 'š' * 24, '𠮷' * 24],
    ]) {
      expect(checkHandle(handle), isNull, reason: handle);
    }
  });

  test('a handle has 3 to 24 characters', () {
    for (final handle in ['', '   ', 'šč', ' šč ', '𠮷𠮷', 'š' * 25]) {
      expect(checkHandle(handle), HandleProblem.length, reason: handle);
    }
  });

  test('a handle has nothing that is invisible, or no letter or digit', () {
    for (final handle in [
      ...['a@example.com', 'a.b', 'Ana😀', '1½2', 'ab\ncd', 'ab\u00a0cd'],
      // Without width, from right to left, and half a character.
      ...['Ana\u200b1', 'Ana\u202e1', 'Ana\ud8001'],
      // Letters and accents that nobody sees.
      ...['\u3164\u3164\u3164', 'Ana\u115f', 'Ana\u034f', 'Ana\ufe0f'],
      // Accents without a letter, and too many on one.
      ...['\u0301Ana', 'Ana \u0301', 'Ana\u0301\u0301\u0301\u0301'],
    ]) {
      expect(checkHandle(handle), HandleProblem.characters, reason: handle);
    }
  });
}
