import 'dart:convert';

import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_core/realm_core.dart' show IntegrationProvider;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../integrations/services/integration_service.dart';
import '../../weather/weather_provider.dart';
import '../repositories/server_health_repository.dart';
import '../service_watch.dart';

/// Tells admins whether the server and what it depends on are working.
///
/// It calls no outside service, because calls can cost money. It only reports
/// how the calls went that the server made anyway.
class ServerHealthService(
  final ServerHealthRepository _database,
  final IntegrationService _integrations, {

  /// The outside services that need a key of the venue.
  required final Map<OutsideService, KeyedService> _keyed,

  /// Whether the server can send notifications.
  required final Future<bool> Function() _canNotify,
  final DateTime Function() _clock = DateTime.now,
}) {
  final DateTime _startedAt = _clock();
  final Map<(OutsideService, String?), ServiceWatch> _watches = {};

  /// Whether the venue has turned the weather on.
  bool hasWeather = false;

  /// Notes how the calls to [service] go, with this [key] if it needs one.
  ServiceWatch watch(OutsideService service, {String? key}) {
    // Tells keys apart without keeping them.
    final mark = key == null ? null : base64.encode(hashSecretToken(key));
    return _watches[(service, mark)] ??= ServiceWatch(clock: _clock);
  }

  /// Follows the calls to [weather], and forgets how those to an earlier one
  /// went. The venue has turned it on.
  WeatherProvider watchWeather(WeatherProvider weather) {
    hasWeather = true;
    _watches.remove((OutsideService.weather, null));
    return WatchedWeather(weather, watch(.weather));
  }

  /// How everything is doing now.
  Future<ServerHealthDto> check() async {
    final delay = await _database.delay();
    final keys = await _savedKeys();
    return ServerHealthDto(
      checkedAt: _clock(),
      startedAt: _startedAt,
      databaseDelay: delay,
      databaseBytes: await _database.size(),
      lastBackupAt: await _database.lastBackupAt(),
      services: [
        for (final service in OutsideService.values)
          await _check(service, keys),
      ],
    );
  }

  /// How only [service] is doing now.
  Future<ServiceHealthDto> checkService(OutsideService service) async =>
      await _check(service, await _savedKeys());

  Future<Map<IntegrationProvider, IntegrationDto>> _savedKeys() async => {
    for (final key in (await _integrations.list()).integrations)
      key.status.provider: key,
  };

  Future<ServiceHealthDto> _check(
    OutsideService service,
    Map<IntegrationProvider, IntegrationDto> keys,
  ) => switch (service) {
    .notifications => _canNotify().then(
      (isOn) => isOn ? _seen(service) : _off(service),
    ),
    .weather => Future.value(hasWeather ? _seen(service) : _off(service)),
    .payments || .till || .assistant || .email || .sms => _withKey(
      service,
      _keyed[service]!,
      keys[_keyed[service]!.provider]!,
    ),
  };

  Future<ServiceHealthDto> _withKey(
    OutsideService service,
    KeyedService keyed,
    IntegrationDto saved,
  ) async {
    if (saved.status.source == .unconfigured) {
      return _off(service);
    }
    final key = await _integrations.keyFor(keyed.provider);
    if (key == null) {
      return ServiceHealthDto(
        service: service,
        isOn: true,
        problem: .unreadableKey,
      );
    }
    if (!keyed.isKey(key)) {
      return ServiceHealthDto(service: service, isOn: true, problem: .key);
    }
    return _seen(service, key: key);
  }

  static ServiceHealthDto _off(OutsideService service) =>
      ServiceHealthDto(service: service, isOn: false);

  ServiceHealthDto _seen(OutsideService service, {String? key}) {
    final ServiceWatch(:workedAt, :failedAt, :trouble) = watch(
      service,
      key: key,
    );
    return ServiceHealthDto(
      service: service,
      isOn: true,
      workedAt: workedAt,
      failedAt: failedAt,
      problem: trouble?.problem,
      detail: trouble?.detail,
    );
  }
}

/// An outside service that needs a key.
typedef KeyedService = ({
  /// Whose key it needs.
  IntegrationProvider provider,

  /// Whether a text can be a key for it.
  bool Function(String key) isKey,
});
