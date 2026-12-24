import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('reads a time as people type it', () {
    for (final (text, minutes) in [
      (' 16:05 ', 965),
      ('16.05', 965),
      ('1605', 965),
      ('9', 540),
      ('24', null),
      ('9:60', null),
      ('', null),
      ('noon', null),
    ]) {
      expect(parseTypedTime(text), minutes, reason: text);
    }
  });
}
