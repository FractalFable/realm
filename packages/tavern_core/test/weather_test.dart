import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('reads places everywhere on earth', () {
    for (final (text, latitude, longitude) in [
      ('51.4779, -0.0015', 51.4779, -0.0015),
      (' -33.856784,151.215297 ', -33.8568, 151.2153),
      ('0,0', 0, 0),
      ('0.0001,-0.0001', 0.0001, -0.0001),
      ('-90, 180', -90, 180),
    ]) {
      final place = WeatherPlace.tryParse(text)!;
      expect((place.latitude, place.longitude), (latitude, longitude));
      expect(WeatherPlace.tryParse(place.text), place);
    }
    expect(WeatherPlace.tryParse('1.00001,2'), WeatherPlace.tryParse('1,2'));
    expect(WeatherPlace.tryParse('1,2'), isNot(WeatherPlace.tryParse('2,1')));
  });

  test('refuses what is not a place', () {
    for (final text in [
      '',
      '51.4779',
      '51,4779, 0,0015', // Commas for decimals.
      '90.1,0',
      '0,-180.1',
      '90.00004,0', // Also if rounding would make it fit.
      'NaN,0',
      '51.4779 N, 0.0015 W',
    ]) {
      expect(WeatherPlace.tryParse(text), isNull, reason: text);
    }
  });

  test('refuses an unknown kind', () {
    expect(WeatherKind.fromName('snow'), WeatherKind.snow);
    expect(() => WeatherKind.fromName('frogs'), throwsArgumentError);
  });
}
