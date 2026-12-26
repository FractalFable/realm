import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../weather/services/weather_service.dart';
import '../repositories/feature_repository.dart';

/// Knows what the venue has turned on, and lets admins change that while the
/// server runs.
///
/// What an admin has decided in the staff app wins over the server's own
/// settings, which say how it is until then. It is all kept in memory, because
/// almost every request asks for it, and only this server changes it.
class FeatureService._(
  final FeatureRepository _repository,

  /// What the server's own settings say.
  final FeaturesDto _defaults, {
  required final Future<bool> Function(String name) _isTimeZone,
  required final WeatherService Function(
    WeatherPlace place,
    WeatherSource source,
  )
  _openForecast,
  required final void Function({required bool isOn})? _onWeather,
  required final void Function()? _onChanged,
}) {
  /// Reads what admins have decided so far, on top of the [defaults].
  ///
  /// [isTimeZone] says whether there is a time zone of that name, and
  /// [openForecast] makes the forecast for a place. It tells [onWeather] whether
  /// there is a forecast, and calls [onChanged] after each change.
  ///
  /// The [problems] say what is wrong with the server's own settings for a
  /// feature. Throws a [StateError] with the first one, or if the time zone does
  /// not exist and a feature needs it, unless an admin has decided about that
  /// feature.
  static Future<FeatureService> open(
    FeatureRepository repository, {
    required FeaturesDto defaults,
    required Future<bool> Function(String name) isTimeZone,
    required WeatherService Function(WeatherPlace place, WeatherSource source)
    openForecast,
    Map<TavernFeature, String> problems = const {},
    void Function({required bool isOn})? onWeather,
    void Function()? onChanged,
  }) async {
    final timeZone = defaults.timeZone;
    final isUsable = timeZone == null || await isTimeZone(timeZone);
    final service = FeatureService._(
      repository,
      isUsable
          ? defaults
          : FeaturesDto(
              wanted: defaults.wanted,
              timeZone: null,
              weatherPlace: defaults.weatherPlace,
              weatherSource: defaults.weatherSource,
              usableWeatherSources: defaults.usableWeatherSources,
            ),
      isTimeZone: isTimeZone,
      openForecast: openForecast,
      onWeather: onWeather,
      onChanged: onChanged,
    );
    await service._read();
    final all = {
      if (!isUsable)
        for (final feature in _onTheClock.intersection(defaults.wanted))
          // They are on by themselves, and no reason not to start.
          if (!const {
            TavernFeature.lateChecklists,
            TavernFeature.happyHour,
          }.contains(feature))
            feature:
                'TIME_ZONE must be a name such as Europe/London, not "$timeZone".',
      ...problems,
    };
    for (final MapEntry(key: feature, value: problem) in all.entries) {
      if (!service.decided.contains(feature)) {
        throw StateError(problem);
      }
    }
    return service;
  }

  late FeaturesDto _now = _defaults;
  Set<TavernFeature> _decided = const {};

  /// The last forecast, also while the weather is off, because it knows when it
  /// may ask again.
  WeatherService? _forecast;
  (WeatherPlace, WeatherSource)? _forecastFor;

  /// Whether the database may know more than this, after an error.
  bool _isStale = false;
  Future<void> _last = Future.value();

  /// How it is now.
  FeaturesDto get now => _now;

  /// What admins have decided in the staff app, so that the server's own
  /// settings no longer count for it.
  Set<TavernFeature> get decided => _decided;

  /// The forecast, while the venue wants one.
  WeatherService? get weather => _now.isOn(.weather) ? _forecast : null;

  /// What is there for guests and staff now, as far as it is up to the venue.
  VenueCapabilities get capabilities => VenueCapabilities(
    onlineOrderingEnabled: _now.isOn(.onlineOrdering),
    takeawayEnabled: _now.isOn(.takeaway),
    reservationsEnabled: _now.isOn(.reservations),
    venueCodeEnabled: _now.isOn(.venueCode),
    songRequestsEnabled: _now.isOn(.songRequests),
    itemOptionsEnabled: _now.isOn(.itemOptions),
    eventsEnabled: _now.isOn(.events),
    triviaEnabled: _now.isOn(.trivia),
    weatherEnabled: _now.isOn(.weather),
  );

  /// Turns a feature on or off, one after another. The account [by] does it.
  Future<ApiResult<FeaturesDto>> change(
    ChangeFeatureRequest request, {
    required String by,
  }) => _inTurn(() => _change(request, by));

  /// Reads the database again if that failed after the last change. Call it from
  /// time to time.
  Future<void> catchUp() => _inTurn(() async {
    if (_isStale) {
      await _tryToRead();
    }
  });

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<ApiResult<FeaturesDto>> _change(
    ChangeFeatureRequest request,
    String by,
  ) async {
    if (_isStale) {
      await _read();
    }
    final feature = request.feature;
    final timeZone = request.timeZone;
    final needsClock = _onTheClock.contains(feature);
    // It would change another feature behind the admin's back.
    if (timeZone != null && !needsClock) {
      return _refuse('timeZone', 'This does not need a time zone.');
    }
    if (feature != .weather) {
      if (request.weatherPlace != null) {
        return _refuse('weatherPlace', 'Only the weather needs a place.');
      }
      if (request.weatherSource != null) {
        return _refuse('weatherSource', 'Only the weather needs a source.');
      }
    }
    if (timeZone != null &&
        // Postgres cannot even be asked for every text.
        !(_timeZone.hasMatch(timeZone) && await _isTimeZone(timeZone))) {
      return _refuse('timeZone', 'There is no such time zone.');
    }
    final next = _now.after(request);
    if (request.isOn) {
      // Also while ordering is off, or it would be missing later.
      if (needsClock && next.timeZone == null) {
        return _refuse('timeZone', 'This needs a time zone.');
      }
      switch (next.needOf(feature)) {
        case .weatherPlace:
          return _refuse('weatherPlace', 'This needs a place.');
        case .weatherSource:
          return _refuse('weatherSource', 'This server cannot use it.');
        // It starts to work as soon as the other feature is on.
        case .timeZone || .ordering || .orderingOrSongs || null:
          break;
      }
    }
    _isStale = true;
    try {
      await _repository.save(
        // With all that it works with now, so that the server's own settings
        // cannot change half of it later.
        ChangeFeatureRequest(
          feature: feature,
          isOn: request.isOn,
          timeZone: needsClock ? next.timeZone : null,
          weatherPlace: feature == .weather ? next.weatherPlace : null,
          weatherSource: feature == .weather ? next.weatherSource : null,
        ),
        noted: _difference(feature, _now, next),
        by: by,
      );
    } on Object {
      await _tryToRead(); // Because it may be stored nevertheless.
      rethrow;
    }
    await _read();
    return Ok(_now);
  }

  /// What the activity log has to know, or `null` if nothing is different.
  static (ActivityKind, ActivityChangeDto)? _difference(
    TavernFeature feature,
    FeaturesDto before,
    FeaturesDto after,
  ) {
    final isOn = after.wanted.contains(feature);
    final hasSwitched = isOn != before.wanted.contains(feature);
    final parts = <ChangedPart>{
      if (after.timeZone != before.timeZone) .timeZone,
      if (after.weatherPlace != before.weatherPlace) .weatherPlace,
      if (after.weatherSource != before.weatherSource) .weatherSource,
    };
    return hasSwitched || parts.isNotEmpty
        ? (
            hasSwitched ? (isOn ? .featureOn : .featureOff) : .featureChanged,
            ActivityChangeDto(feature: feature, parts: parts),
          )
        : null;
  }

  Future<void> _tryToRead() async {
    try {
      await _read();
    } on Object catch (e) {
      // Such as a database that is away. [catchUp] tries again.
      stderr.writeln('Features not read: ${e.runtimeType}');
    }
  }

  Future<void> _read() async {
    final saved = await _repository.load();
    final before = _now;
    _decided = TavernFeature.values.where(saved.switches.containsKey).toSet();
    _now = FeaturesDto(
      wanted: {
        for (final feature in TavernFeature.values)
          if (saved.switches[feature] ?? _defaults.wanted.contains(feature))
            feature,
      },
      timeZone: saved.timeZone ?? _defaults.timeZone,
      weatherPlace: saved.weatherPlace ?? _defaults.weatherPlace,
      weatherSource: saved.weatherSource ?? _defaults.weatherSource,
      usableWeatherSources: _defaults.usableWeatherSources,
    );
    _isStale = false;
    final isForecasting = _now.isOn(.weather);
    if (isForecasting) {
      final place = _now.weatherPlace!; // Or it would not be on.
      final source = _now.weatherSource;
      if ((place, source) != _forecastFor) {
        _forecast = _openForecast(place, source);
        _forecastFor = (place, source);
      }
    }
    _onWeather?.call(isOn: isForecasting);
    if (_now != before) {
      _onChanged?.call();
    }
  }

  /// What works only at the right time by the venue's one clock.
  static const Set<TavernFeature> _onTheClock = {
    .takeaway,
    .reservations,
    .lateChecklists,
    .happyHour,
  };

  static final _timeZone = RegExp(r'^[A-Za-z0-9_+/-]{1,64}$');

  static ApiResult<FeaturesDto> _refuse(String field, String message) => Err(
    ApiError(
      code: .validationFailed,
      message: message,
      fieldErrors: {field: message},
    ),
  );
}
