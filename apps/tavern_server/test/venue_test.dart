import 'dart:convert';
import 'dart:io';

import 'package:relic/relic.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final class _BrokenVenueRepository implements VenueRepository {
  @override
  Future<Venue> load() => throw StateError('password hunter2');
}

Future<(int, Map<String, Object?>)> _get(
  String path,
  VenueRepository? venue,
) async {
  final app = createTavernServerApp(venue: venue);
  final server = await app.serve(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  final client = HttpClient();
  addTearDown(() async {
    client.close(force: true);
    await app.close();
  });
  final request = await client.get('127.0.0.1', server.port, path);
  final response = await request.close();
  final json = jsonDecode(await utf8.decodeStream(response));
  return (response.statusCode, json as Map<String, Object?>);
}

Venue _read(Object? json) {
  final dir = Directory.systemTemp.createTempSync('venue_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/venue.json');
  return readVenueFile(file..writeAsStringSync(jsonEncode(json)));
}

void main() {
  test('serves the branding and hours of the example venue', () async {
    final venue = InMemoryVenueRepository(
      readVenueFile(File('example/example_venue.json')),
    );
    final (status, bootstrap) = await _get(getVenueBootstrap.path, venue);
    expect(status, 200);
    final branding = VenueBootstrap.fromJson(bootstrap).branding;
    expect(branding.primaryColorArgb, 0xFF6B2D5C);
    expect(branding.tagline, 'Good food and drinks');

    final (hoursStatus, json) = await _get(getOpeningHours.path, venue);
    expect(hoursStatus, 200);
    final hours = OpeningHoursDto.fromJson(json);
    expect(hours.weekly[Weekday.friday], hasLength(2));
    expect(hours.weekly[Weekday.sunday], isNull);
    expect(hours.specialDays, hasLength(2));
  });

  test('serves a placeholder without hours by default', () async {
    final (_, bootstrap) = await _get(getVenueBootstrap.path, null);
    expect(VenueBootstrap.fromJson(bootstrap).branding.name, 'Example Venue');
    final (status, hours) = await _get(getOpeningHours.path, null);
    expect(status, 200);
    expect(OpeningHoursDto.fromJson(hours).isEmpty, isTrue);
  });

  test('a failing source gives a plain 500', () async {
    for (final path in [getVenueBootstrap.path, getOpeningHours.path]) {
      final (status, body) = await _get(path, _BrokenVenueRepository());
      expect(status, 500);
      expect('$body', isNot(contains('hunter2')));
    }
  });

  test('refuses a broken venue file and says what is wrong', () {
    const branding = {'name': 'Example Venue', 'primaryColor': '#6b2d5c'};
    expect(
      _read({'branding': branding}).branding,
      InMemoryVenueRepository.placeholder.branding,
    );
    expect(
      _read({
        'branding': branding,
        'openingHours': {'weekly': <String, Object?>{}},
      }).openingHours.isEmpty,
      isTrue,
    );
    for (final (json, cause) in <(Object?, String)>[
      (const <Object?>[], 'JSON object'),
      (<String, Object?>{}, 'branding'),
      ({'branding': branding, 'openingHour': null}, 'openingHour'),
      (
        {'branding': branding, 'openingHours': const <Object?>[]},
        'openingHours',
      ),
      (
        {
          'branding': {...branding, 'tagLine': 'Hi'},
        },
        'tagLine',
      ),
      (
        {
          'branding': {...branding, 'name': ' '},
        },
        'name',
      ),
      (
        {
          'branding': {...branding, 'logoUrl': 'logo.png'},
        },
        'logoUrl',
      ),
      for (final (hours, typo) in <(Map<String, Object?>, String)>[
        (
          {'weekly': <String, Object?>{}, 'specialDay': <Object?>[]},
          'specialDay',
        ),
        (
          {
            'weekly': <String, Object?>{},
            'specialDays': [
              {'date': '2026-12-25', 'periods': <Object?>[], 'notes': 'Hi'},
            ],
          },
          'notes',
        ),
        (
          {
            'weekly': {
              'monday': [
                {'opens': '10:00', 'closes': '12:00', 'close': '14:00'},
              ],
            },
          },
          'close',
        ),
      ])
        ({'branding': branding, 'openingHours': hours}, '"$typo"'),
      for (final color in ['6B2D5C', '#6B2D5', 'red', null, 7024988])
        (
          {
            'branding': {...branding, 'primaryColor': color},
          },
          'primaryColor',
        ),
      (
        {
          'branding': branding,
          'openingHours': {
            'weekly': {
              'monday': [
                {'opens': '10:00', 'closes': '24:00'},
              ],
            },
          },
        },
        'closes',
      ),
    ]) {
      expect(
        () => _read(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('venue.json'), contains(cause)),
          ),
        ),
        reason: '$json',
      );
    }
  });
}
