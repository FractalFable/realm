import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('new codes are valid, and differ from the one before', () {
    final codes = {for (var i = 0; i < 200; i++) VenueCode.random()};
    expect(codes.length, greaterThan(190));
    for (final code in codes) {
      expect(VenueCode.fromJson(code.toJson()), code);
      expect(VenueCode.random(other: code), isNot(code));
    }
  });

  test('reads what guests type', () {
    final code = VenueCode('7KQ4');
    for (final input in ['7KQ4', '7kq4', ' 7k q4\n']) {
      expect(VenueCode.tryParse(input), code);
    }
    for (final input in ['', '7KQ', '7KQ44', '7KO4', '7K04', '7K-4', '7Kč4']) {
      expect(VenueCode.tryParse(input), isNull);
    }
  });

  test('refuses anything else as JSON', () {
    for (final json in [null, 1234, '7kq4', '7KQ', '7KQ4\n']) {
      expect(() => VenueCode.fromJson(json), throwsArgumentError);
    }
  });
}
