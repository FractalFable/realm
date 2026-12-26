import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Which optional parts of Tavern the venue wants, and what they need to know.
@immutable
class FeaturesDto({
  required Set<TavernFeature> wanted,

  /// Where the venue's clock is, such as `Europe/London`, or `null` if nobody
  /// has said.
  required final String? timeZone,

  /// Where to forecast the weather, or `null` if nobody has said.
  required final WeatherPlace? weatherPlace,

  /// Who makes the weather forecast.
  required final WeatherSource weatherSource,
  required Set<WeatherSource> usableWeatherSources,
}) {
  /// Decodes a [FeaturesDto] from JSON.
  factory FeaturesDto.fromJson(Map<String, Object?> json) => FeaturesDto(
    wanted: listField(json, 'wanted', TavernFeature.fromName).toSet(),
    timeZone: field(json, 'timeZone'),
    weatherPlace: _placeField(json),
    weatherSource: .fromName(field(json, 'weatherSource')),
    usableWeatherSources: listField(
      json,
      'usableWeatherSources',
      WeatherSource.fromName,
    ).toSet(),
  );

  /// What the venue has turned on. Some of it may not work yet: see [needOf].
  final Set<TavernFeature> wanted = Set.unmodifiable(wanted);

  /// The weather services that this server can use.
  final Set<WeatherSource> usableWeatherSources = Set.unmodifiable(
    usableWeatherSources,
  );

  /// What [feature] lacks before it can work, whether or not it is [wanted], or
  /// `null` if nothing.
  FeatureNeed? needOf(TavernFeature feature) {
    final canOrder = wanted.contains(TavernFeature.onlineOrdering);
    return switch (feature) {
      .takeaway when !canOrder => .ordering,
      .takeaway ||
      .reservations ||
      .lateChecklists ||
      .happyHour when timeZone == null => .timeZone,
      .venueCode
          when !canOrder && !wanted.contains(TavernFeature.songRequests) =>
        .orderingOrSongs,
      .weather when weatherPlace == null => .weatherPlace,
      .weather when !usableWeatherSources.contains(weatherSource) =>
        .weatherSource,
      _ => null,
    };
  }

  /// Whether [feature] is there for guests and staff.
  bool isOn(TavernFeature feature) =>
      wanted.contains(feature) && needOf(feature) == null;

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'wanted': [for (final feature in wanted) feature.name],
    'timeZone': timeZone,
    'weatherPlace': weatherPlace?.text,
    'weatherSource': weatherSource.name,
    'usableWeatherSources': [
      for (final source in usableWeatherSources) source.name,
    ],
  };

  /// These features after an admin has asked for [change].
  FeaturesDto after(ChangeFeatureRequest change) => FeaturesDto(
    wanted: change.isOn
        ? {...wanted, change.feature}
        : wanted.difference({change.feature}),
    timeZone: change.timeZone ?? timeZone,
    weatherPlace: change.weatherPlace ?? weatherPlace,
    weatherSource: change.weatherSource ?? weatherSource,
    usableWeatherSources: usableWeatherSources,
  );

  @override
  bool operator ==(Object other) =>
      other is FeaturesDto &&
      _sameSet(other.wanted, wanted) &&
      other.timeZone == timeZone &&
      other.weatherPlace == weatherPlace &&
      other.weatherSource == weatherSource &&
      _sameSet(other.usableWeatherSources, usableWeatherSources);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(wanted),
    timeZone,
    weatherPlace,
    weatherSource,
    Object.hashAllUnordered(usableWeatherSources),
  );

  @override
  String toString() => 'FeaturesDto(${toJson()})';
}

bool _sameSet<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);

WeatherPlace? _placeField(Map<String, Object?> json) =>
    switch (field<String?>(json, 'weatherPlace')) {
      null => null,
      final text =>
        WeatherPlace.tryParse(text) ??
            (throw ArgumentError.value(
              text,
              'weatherPlace',
              'Expected latitude and longitude.',
            )),
    };

/// Asks to turn one feature on or off. What it needs to know can come with it,
/// and stays as it is where that is `null`.
@immutable
class const ChangeFeatureRequest({
  required final TavernFeature feature,
  required final bool isOn,

  /// For what depends on the time, such as [TavernFeature.takeaway], which all
  /// share it: where the venue's clock is.
  final String? timeZone,

  /// For [TavernFeature.weather]: where to forecast it.
  final WeatherPlace? weatherPlace,

  /// For [TavernFeature.weather]: who makes the forecast.
  final WeatherSource? weatherSource,
}) {
  /// Decodes a [ChangeFeatureRequest] from JSON.
  factory ChangeFeatureRequest.fromJson(Map<String, Object?> json) =>
      ChangeFeatureRequest(
        feature: .fromName(field(json, 'feature')),
        isOn: field(json, 'isOn'),
        timeZone: field(json, 'timeZone'),
        weatherPlace: _placeField(json),
        weatherSource: switch (field<String?>(json, 'weatherSource')) {
          null => null,
          final name => .fromName(name),
        },
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'feature': feature.name,
    'isOn': isOn,
    'timeZone': timeZone,
    'weatherPlace': weatherPlace?.text,
    'weatherSource': weatherSource?.name,
  };

  @override
  bool operator ==(Object other) =>
      other is ChangeFeatureRequest &&
      other.feature == feature &&
      other.isOn == isOn &&
      other.timeZone == timeZone &&
      other.weatherPlace == weatherPlace &&
      other.weatherSource == weatherSource;

  @override
  int get hashCode =>
      Object.hash(feature, isOn, timeZone, weatherPlace, weatherSource);

  @override
  String toString() => 'ChangeFeatureRequest(${toJson()})';
}
