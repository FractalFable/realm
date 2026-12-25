import 'dart:async';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

final _start = DateTime.utc(2026, 12, 28, 10);

/// Forecasts two days of sun from [_start], or fails.
final class _FakeProvider implements WeatherProvider {
  bool isDown = false;
  Duration freshness = const Duration(minutes: 30);
  Future<void>? delay;
  final List<WeatherReport?> asked = [];

  late DateTime now = _start;

  @override
  Future<WeatherReport> fetch({WeatherReport? last}) async {
    asked.add(last);
    await delay;
    if (isDown) {
      throw const WeatherException('Down.');
    }
    return WeatherReport(
      forecast: WeatherForecastDto(
        credit: 'Example Weather',
        periods: [
          for (var hour = 0; hour < 48; hour++)
            WeatherPeriodDto(
              startsAt: _start.add(Duration(hours: hour)),
              hours: 1,
              kind: .clear,
              temperature: 20,
              precipitation: 0,
              windSpeed: 1,
            ),
        ],
      ),
      freshUntil: now.add(freshness),
      version: 'v${asked.length}',
    );
  }
}

void main() {
  late _FakeProvider provider;
  late WeatherService weather;
  setUp(() {
    provider = _FakeProvider();
    weather = WeatherService(provider, clock: () => provider.now);
  });
  void wait(Duration time) => provider.now = provider.now.add(time);

  group('the service', () {
    test('asks again only once the answer has expired', () async {
      final both = Completer<void>();
      provider.delay = both.future;
      final answers = [weather.forecast(), weather.forecast()];
      both.complete();
      for (final answer in await Future.wait(answers)) {
        expect(answer.valueOrNull!.periods, hasLength(48));
      }
      wait(const Duration(minutes: 29));
      await weather.forecast();
      expect(provider.asked, [null]);
      wait(const Duration(minutes: 1));
      await weather.forecast();
      expect(provider.asked.last?.version, 'v1');
    });

    test('leaves out what is over', () async {
      await weather.forecast();
      wait(const Duration(hours: 1, minutes: 30));
      final forecast = (await weather.forecast()).valueOrNull!;
      expect(
        forecast.periods.first.startsAt,
        _start.add(const Duration(hours: 1)),
      );
    });

    test('never asks twice in ten minutes', () async {
      provider.freshness = const Duration(days: -1);
      await weather.forecast();
      wait(const Duration(minutes: 9));
      await weather.forecast();
      expect(provider.asked, hasLength(1));
    });

    test(
      'keeps the last forecast for a day while the source is down',
      () async {
        await weather.forecast();
        provider.isDown = true;
        wait(const Duration(hours: 23));
        expect((await weather.forecast()).valueOrNull!.periods, hasLength(25));
        await weather.forecast();
        expect(provider.asked, hasLength(2)); // Not at once again.
        wait(const Duration(hours: 1));
        expect(
          (await weather.forecast()).errorOrNull?.code,
          ApiErrorCode.serviceUnavailable,
        );
        provider.isDown = false;
        wait(const Duration(minutes: 10));
        expect((await weather.forecast()).isOk, isTrue);
      },
    );
  });

  group('the route', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    test('shows all staff the forecast, and nobody else', () async {
      final venue = await openVenue(postgres, weather: weather);
      final seen = await venue.waiter.call(getWeather, const EmptyPayload());
      expect(seen.valueOrNull!.credit, 'Example Weather');
      final guest = await venue.guest.call(getWeather, const EmptyPayload());
      expect(guest.errorOrNull?.code, ApiErrorCode.unauthorized);
      final bootstrap = await venue.guest.call(
        getVenueBootstrap,
        const EmptyPayload(),
      );
      expect(bootstrap.valueOrNull!.capabilities.weatherEnabled, isTrue);
    });

    test('says that weather is off without a place', () async {
      final venue = await openVenue(postgres);
      final bootstrap = await venue.guest.call(
        getVenueBootstrap,
        const EmptyPayload(),
      );
      expect(bootstrap.valueOrNull!.capabilities.weatherEnabled, isFalse);
    });
  });
}
