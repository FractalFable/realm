import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show Pool;
import 'package:realm_auth/realm_auth.dart' show PasswordHasher;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/src/features/repositories/feature_repository.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
final _london = WeatherPlace.tryParse('51.4779,-0.0015')!;

FeaturesDto _settings({
  Set<TavernFeature> wanted = const {.onlineOrdering, .events},
  String? timeZone,
  WeatherPlace? place,
  Set<WeatherSource> usable = const {.metNorway, .arso},
}) => FeaturesDto(
  wanted: wanted,
  timeZone: timeZone,
  weatherPlace: place,
  weatherSource: .metNorway,
  usableWeatherSources: usable,
);

void main() {
  late TestPostgres postgres;
  late OpenVenue venue;
  late FeatureService features;
  late List<(WeatherPlace, WeatherSource)> opened;
  late Pool<void> pool;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  /// What a server with [settings] makes of the database.
  Future<FeatureService> start([FeaturesDto? settings]) =>
      venue.database.features(
        settings ?? _settings(),
        openWeather: (place, source) {
          opened.add((place, source));
          return _Calm();
        },
      );
  setUp(() async {
    opened = [];
    venue = await openVenue(
      postgres,
      hasher: const PasswordHasher(),
      capabilities: () => features.capabilities,
      forecasting: () => features.weather,
      features: (database) async => features = await database.features(
        _settings(),
        openWeather: (place, source) {
          opened.add((place, source));
          return _Calm();
        },
      ),
    );
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
  });

  Future<ApiResult<FeaturesDto>> change(
    TavernFeature feature, {
    bool isOn = true,
    String? timeZone,
    WeatherPlace? place,
    WeatherSource? source,
    Browser? by,
  }) => (by ?? venue.boss).call(
    changeFeature,
    ChangeFeatureRequest(
      feature: feature,
      isOn: isOn,
      timeZone: timeZone,
      weatherPlace: place,
      weatherSource: source,
    ),
  );
  Future<VenueCapabilities> seen() async => (await venue.guest.call(
    getVenueBootstrap,
    _none,
  )).valueOrNull!.capabilities;

  test('only admins see and change them', () async {
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      expect((await who.call(getFeatures, _none)).errorOrNull?.code, code);
      final result = await change(.events, isOn: false, by: who);
      expect(result.errorOrNull?.code, code);
    }
    expect(
      (await venue.boss.call(getFeatures, _none)).valueOrNull,
      _settings(),
    );
  });

  test('a change counts at once, and the screens hear about it', () async {
    final socket = await venue.waiter.listen();
    final type = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .first;
    expect((await seen()).songRequestsEnabled, isFalse);
    final result = await change(.songRequests);
    expect(result.valueOrNull!.wanted, contains(TavernFeature.songRequests));
    expect(await type, featuresChangedEvent);
    await socket.close();
    expect((await seen()).songRequestsEnabled, isTrue);
    expect((await venue.waiter.call(getSongRequests, _none)).isOk, isTrue);
    await change(.events, isOn: false);
    expect((await seen()).eventsEnabled, isFalse);
    expect((await venue.guest.download(getEvents.path)).status, 404);
  });

  test("what an admin said wins over the server's settings", () async {
    // Nobody has said anything, so the settings count, also new ones.
    expect((await start(_settings(wanted: {.trivia}))).now.wanted, {
      TavernFeature.trivia,
    });
    await change(.events, isOn: false);
    await change(.trivia);
    final again = await start();
    expect(again.now.wanted, {
      TavernFeature.onlineOrdering,
      TavernFeature.trivia,
    });
    expect(again.decided, {TavernFeature.events, TavernFeature.trivia});
    // Ordering is still up to the settings.
    final other = await start(_settings(wanted: {.events}));
    expect(other.now.wanted, {TavernFeature.trivia});
  });

  test('takeaway needs a time zone that exists', () async {
    for (final (timeZone, isOn) in [
      (null, true),
      ('Nowhere', true),
      ('CET', true),
      ("x' OR 1=1", true),
      ('\u0000', true),
      ('', true),
      ('Nowhere/Else', false),
    ]) {
      final result = await change(.takeaway, isOn: isOn, timeZone: timeZone);
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
      expect(result.errorOrNull!.fieldErrors, contains('timeZone'));
    }
    expect((await seen()).takeawayEnabled, isFalse);
    expect((await change(.takeaway, timeZone: 'Asia/Tokyo')).isOk, isTrue);
    expect((await seen()).takeawayEnabled, isTrue);
    // It keeps the time zone while it is off.
    await change(.takeaway, isOn: false);
    expect((await change(.takeaway)).valueOrNull!.timeZone, 'Asia/Tokyo');
  });

  test('reservations use the same clock, also without ordering', () async {
    await change(.onlineOrdering, isOn: false);
    final refused = await change(.reservations);
    expect(refused.errorOrNull!.fieldErrors, contains('timeZone'));
    await change(.reservations, timeZone: 'Asia/Tokyo');
    expect((await seen()).reservationsEnabled, isTrue);
    expect((await change(.takeaway)).valueOrNull!.timeZone, 'Asia/Tokyo');
    await change(.reservations, isOn: false);
    expect((await seen()).reservationsEnabled, isFalse);
    // Its own time zone stays, whatever the settings say later.
    final later = await start(_settings(timeZone: 'UTC'));
    expect(later.now.timeZone, 'Asia/Tokyo');
  });

  test("the clock follows the venue's time zone", () async {
    final clock = venue.database.clockOf(features);
    Future<Duration> ahead() async {
      final (:moment, :local) = await clock.now();
      return local.difference(moment.toUtc());
    }

    expect(await ahead(), Duration.zero);
    await change(.takeaway, timeZone: 'Asia/Tokyo');
    expect(await ahead(), const Duration(hours: 9));
    await change(.takeaway, timeZone: 'Asia/Kolkata');
    expect(await ahead(), const Duration(hours: 5, minutes: 30));
  });

  test(
    'tells of late checklists only when they are on, by the clock',
    () async {
      await venue.boss.call(
        saveChecklist,
        SaveChecklistRequest(
          id: null,
          name: 'Toilets',
          tasks: const ['Soap'],
          schedule: ChecklistSchedule(
            days: Weekday.values.toSet(),
            hours: .parse(opens: '00:00', closes: '00:00'),
            everyMinutes: 60,
          ),
        ),
      );
      await pool.execute(
        "UPDATE checklists SET changed_at = now() - interval '2 days'",
      );
      for (final (settings, isTold) in [
        (_settings(timeZone: 'UTC'), false),
        (_settings(wanted: {.lateChecklists}), false),
        (_settings(wanted: {.lateChecklists}, timeZone: 'UTC'), true),
      ]) {
        await venue.database.tellLateChecklists(await start(settings));
        final told = await pool.execute('SELECT FROM checklist_notices');
        expect(told.isNotEmpty, isTold, reason: '$settings');
      }
    },
  );

  test('takeaway comes back together with ordering', () async {
    await change(.takeaway, timeZone: 'UTC');
    await change(.onlineOrdering, isOn: false);
    expect((await seen()).takeawayEnabled, isFalse);
    await change(.onlineOrdering);
    expect((await seen()).takeawayEnabled, isTrue);
  });

  test('takeaway needs its time zone also while ordering is off', () async {
    await change(.onlineOrdering, isOn: false);
    final refused = await change(.takeaway);
    expect(refused.errorOrNull!.fieldErrors, contains('timeZone'));
    expect((await change(.takeaway, timeZone: 'UTC')).isOk, isTrue);
    expect((await seen()).takeawayEnabled, isFalse);
  });

  test('a change takes only what belongs to its feature', () async {
    for (final (result, field) in [
      (await change(.events, timeZone: 'UTC'), 'timeZone'),
      (await change(.weather, timeZone: 'UTC', place: _london), 'timeZone'),
      (await change(.takeaway, place: _london), 'weatherPlace'),
      (await change(.events, source: .arso), 'weatherSource'),
    ]) {
      expect(result.errorOrNull!.fieldErrors.keys, [field]);
    }
    expect((await start()).now, _settings());
  });

  Future<String> boss() async =>
      (await venue.database.staff.list()).members.first.accountId;

  test('a decision keeps the details that the settings had then', () async {
    final before = await start(_settings(timeZone: 'UTC', place: _london));
    for (final feature in [TavernFeature.takeaway, TavernFeature.weather]) {
      final result = await before.change(
        ChangeFeatureRequest(feature: feature, isOn: true),
        by: await boss(),
      );
      expect(result.isOk, isTrue);
    }
    final after = await start(
      _settings(
        timeZone: 'Nowhere',
        place: WeatherPlace.tryParse('1,2'),
        wanted: {.onlineOrdering, .takeaway},
      ),
    );
    expect(after.now.timeZone, 'UTC');
    expect(after.now.weatherPlace, _london);
    expect(after.capabilities.takeawayEnabled, isTrue);
  });

  test('the forecast follows the place', () async {
    final refused = await change(.weather);
    expect(refused.errorOrNull!.fieldErrors, contains('weatherPlace'));
    expect(opened, isEmpty);
    await change(.weather, place: _london);
    expect(opened, [(_london, WeatherSource.metNorway)]);
    expect((await seen()).weatherEnabled, isTrue);
    expect((await venue.waiter.call(getWeather, _none)).isOk, isTrue);
    final weather = features.weather;
    await change(.trivia);
    // Not another one, which would ask again too early.
    expect(features.weather, same(weather));
    await change(.weather, isOn: false);
    expect(features.weather, isNull);
    await change(.weather);
    expect(features.weather, same(weather));
    await change(.weather, source: .arso);
    expect(opened.last, (_london, WeatherSource.arso));
    expect(opened, hasLength(2));
    await change(.weather, isOn: false);
    expect(features.weather, isNull);
    expect((await venue.waiter.download(getWeather.path)).status, 404);
    final health = await venue.boss.call(getServerHealth, _none);
    expect(
      health.valueOrNull!.services.firstWhere((s) => s.service == .weather),
      ServiceHealthDto(service: .weather, isOn: false),
    );
    expect((await start()).now.weatherPlace, _london);
  });

  test('the activity log says who changed what', () async {
    Future<List<(ActivityKind, String?, ActivityChangeDto?)>> log() async => [
      for (final entry in (await venue.boss.call(
        getActivityLog,
        const ActivityLogRequest(group: .settings),
      )).valueOrNull!.entries)
        (entry.kind, entry.by, entry.change),
    ];
    await change(.weather); // Refused, because it needs a place.
    await change(.weather, place: _london);
    await change(.weather, place: _london); // As it was.
    await change(.weather, source: .arso);
    await change(.weather, isOn: false);
    ActivityChangeDto weather([Set<ChangedPart> parts = const {}]) =>
        ActivityChangeDto(feature: .weather, parts: parts);
    expect(await log(), [
      (ActivityKind.featureOff, 'boss@example.com', weather()),
      (
        ActivityKind.featureChanged,
        'boss@example.com',
        weather(const {.weatherSource}),
      ),
      (
        ActivityKind.featureOn,
        'boss@example.com',
        weather(const {.weatherPlace}),
      ),
    ]);
  });

  test('a weather service that the server cannot use stays off', () async {
    await change(.weather, place: _london);
    final moved = await start(_settings(usable: {.arso}));
    expect(moved.weather, isNull);
    expect(moved.capabilities.weatherEnabled, isFalse);
    final refused = await moved.change(
      const ChangeFeatureRequest(feature: .weather, isOn: true),
      by: await boss(),
    );
    expect(refused.errorOrNull!.fieldErrors, contains('weatherSource'));
    final result = await moved.change(
      const ChangeFeatureRequest(
        feature: .weather,
        isOn: true,
        weatherSource: .arso,
      ),
      by: await boss(),
    );
    expect(result.isOk, isTrue);
    expect(moved.weather, isNotNull);
  });

  test('changes at the same time all count', () async {
    final results = await Future.wait([
      change(.events, isOn: false),
      change(.trivia),
      change(.songRequests),
      change(.takeaway),
      change(.venueCode),
    ]);
    expect(results.map((result) => result.isOk), [
      true,
      true,
      true,
      false, // Without a time zone.
      true,
    ]);
    const wanted = {
      TavernFeature.onlineOrdering,
      TavernFeature.trivia,
      TavernFeature.songRequests,
      TavernFeature.venueCode,
    };
    expect(features.now.wanted, wanted);
    expect((await start()).now, features.now);
  });

  test('goes on after the database has failed', () async {
    await pool.execute('ALTER TABLE feature_switches RENAME TO gone');
    final failed = await change(.trivia);
    expect(failed.errorOrNull?.code, ApiErrorCode.internalError);
    expect((await seen()).triviaEnabled, isFalse);
    await pool.execute('ALTER TABLE gone RENAME TO feature_switches');
    expect((await change(.trivia)).isOk, isTrue);
    expect((await seen()).triviaEnabled, isTrue);
  });

  test('catches up when it could not see what it had stored', () async {
    final repository = _Flaky();
    var changes = 0;
    final service = await FeatureService.open(
      repository,
      defaults: _settings(),
      isTimeZone: (_) async => true,
      openForecast: (_, _) => WeatherService(_Calm()),
      onChanged: () => changes++,
    );
    const request = ChangeFeatureRequest(feature: .trivia, isOn: true);

    // It was stored, but the answer got lost, and then the database was away.
    repository
      ..loseAnswer = true
      ..isAway = true;
    await expectLater(
      service.change(request, by: 'ana'),
      throwsA(isA<StateError>().having((e) => e.message, 'why', 'lost')),
    );
    expect(service.capabilities.triviaEnabled, isFalse);
    await service.catchUp();
    expect(service.capabilities.triviaEnabled, isFalse);
    repository.isAway = false;
    await service.catchUp();
    expect(service.capabilities.triviaEnabled, isTrue);
    expect(changes, 1);

    // From then on, it does not read again for nothing.
    final loads = repository.loads;
    await service.catchUp();
    expect(repository.loads, loads);
  });

  test('ignores what a newer server has stored', () async {
    await pool.execute("INSERT INTO feature_switches VALUES ('karaoke', true)");
    await pool.execute(
      "INSERT INTO feature_details (weather_source) VALUES ('frogs')",
    );
    expect((await start()).now, _settings());
  });

  test('a wrong time zone in the settings stops only what needs it', () async {
    final ignored = await start(_settings(timeZone: 'Nowhere'));
    expect(ignored.now, _settings());
    // These are on by themselves, so they are no reason not to start.
    final late = await start(
      _settings(wanted: {.lateChecklists}, timeZone: 'Nowhere'),
    );
    expect(late.now.isOn(.lateChecklists), isFalse);
    for (final feature in [
      TavernFeature.takeaway,
      TavernFeature.reservations,
    ]) {
      await expectLater(
        start(
          _settings(wanted: {.onlineOrdering, feature}, timeZone: 'Nowhere'),
        ),
        throwsStateError,
      );
    }
  });

  test('the program takes its settings, until an admin decides', () async {
    // It starts six times. Compiling it for each took longer than the test may.
    final folder = await Directory.systemTemp.createTemp('tavern_program');
    addTearDown(() => folder.delete(recursive: true));
    final program = '${folder.path}/tavern_server.dill';
    final compiled = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'kernel',
      'bin/tavern_server.dart',
      '-o',
      program,
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    final url = {
      'DATABASE_URL': venue.databaseUrl,
      'MIGRATIONS_DIR': 'migrations',
      'AUTH_MIGRATIONS_DIR': '../../packages/realm_auth/migrations',
    };
    Future<(VenueCapabilities, String)> run(
      Map<String, String> settings, {
      Future<void> Function(Browser boss)? check,
    }) async {
      final process = await Process.start(
        Platform.resolvedExecutable,
        [program],
        environment: {...url, ...settings, 'PORT': '0'},
      );
      final lines = <String>[];
      final output = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .asBroadcastStream();
      final all = output.forEach(lines.add);
      final line = await output.firstWhere((l) => l.contains('listening on'));
      final guest = Browser(int.parse(line.split(':').last));
      final result = await guest.call(getVenueBootstrap, _none);
      if (check != null) {
        await guest.call(
          signIn,
          const SignInRequest(
            email: 'boss@example.com',
            password: 'kava ob petih',
          ),
        );
        await check(guest);
      }
      guest.close();
      process.kill();
      await process.exitCode;
      await all;
      return (result.valueOrNull!.capabilities, lines.join('\n'));
    }

    final settings = {
      'TAKEAWAY': 'true',
      'TIME_ZONE': 'Europe/London',
      'VENUE_CODE': 'true',
      'TRIVIA': 'false',
      'WEATHER_LOCATION': '46.05,14.5',
      'WEATHER_SOURCE': 'arso',
    };
    final (before, quiet) = await run(settings);
    const expected = VenueCapabilities(
      onlineOrderingEnabled: true,
      takeawayEnabled: true,
      venueCodeEnabled: true,
      itemOptionsEnabled: true,
      eventsEnabled: true,
      weatherEnabled: true,
    );
    expect(before.toJson(), expected.toJson());
    expect(quiet, isNot(contains('no longer count')));

    await change(.venueCode, isOn: false);
    await change(.trivia);
    final (after, output) = await run(settings);
    expect(
      after,
      expected.copyWith(venueCodeEnabled: false, triviaEnabled: true),
    );
    expect(output, contains('no longer count for them: VENUE_CODE, TRIVIA.'));

    // An admin who turns the weather on gets the source of the settings.
    final (dry, _) = await run(
      {'WEATHER_SOURCE': 'arso', 'PUBLIC_URL': 'https://example.com'},
      check: (boss) async {
        final now = (await boss.call(getFeatures, _none)).valueOrNull!;
        expect(now.weatherSource, WeatherSource.arso);
        expect(now.usableWeatherSources, hasLength(2));
      },
    );
    expect(dry.weatherEnabled, isFalse);
    // Without a place, it did not matter so far what the source is.
    await run({'WEATHER_SOURCE': 'frogs'});

    // What no longer counts may be wrong, and does not stop the server.
    await change(.takeaway, timeZone: 'UTC');
    await change(.reservations);
    await change(.weather, place: _london);
    final (wrong, hints) = await run({
      'TAKEAWAY': 'true',
      'RESERVATIONS': 'true',
      'TRIVIA': 'perhaps',
      'WEATHER_LOCATION': 'here',
    });
    expect(wrong.takeawayEnabled, isTrue);
    expect(wrong.reservationsEnabled, isTrue);
    expect(wrong.triviaEnabled, isTrue);
    expect(wrong.weatherEnabled, isFalse);
    expect(hints, contains('TAKEAWAY, TIME_ZONE, VENUE_CODE, RESERVATIONS'));
    expect(hints, contains('WEATHER_LOCATION, WEATHER_SOURCE'));
    expect(hints, contains('needs PUBLIC_URL'));
    // The rest still counts.
    final failed = await Process.run(
      Platform.resolvedExecutable,
      [program],
      environment: {...url, 'EVENTS': 'perhaps', 'PORT': '0'},
    );
    expect(failed.exitCode, 1);
    expect(failed.stderr, contains('EVENTS must be true or false'));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

/// A weather service that knows nothing of note.
class _Calm implements WeatherProvider {
  @override
  Future<WeatherReport> fetch({WeatherReport? last}) async => WeatherReport(
    forecast: WeatherForecastDto(credit: 'Example', periods: const []),
    freshUntil: DateTime.now().add(const Duration(hours: 1)),
    version: null,
  );
}

/// A database that fails when it is told to.
class _Flaky implements FeatureRepository {
  final Map<TavernFeature, bool> _switches = {};
  bool loseAnswer = false;
  bool isAway = false;
  int loads = 0;

  @override
  Future<SavedFeatures> load() async {
    loads++;
    return isAway
        ? throw StateError('away')
        : (
            switches: {..._switches},
            timeZone: null,
            weatherPlace: null,
            weatherSource: null,
          );
  }

  @override
  Future<void> save(
    ChangeFeatureRequest change, {
    required (ActivityKind, ActivityChangeDto)? noted,
    required String by,
  }) async {
    _switches[change.feature] = change.isOn;
    if (loseAnswer) {
      throw StateError('lost');
    }
  }
}
