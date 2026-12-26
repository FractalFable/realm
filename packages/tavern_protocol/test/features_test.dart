import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

FeaturesDto _features(
  Set<TavernFeature> wanted, {
  String? timeZone,
  String? place,
  WeatherSource source = .metNorway,
  Set<WeatherSource> usable = const {.metNorway, .arso},
}) => FeaturesDto(
  wanted: wanted,
  timeZone: timeZone,
  weatherPlace: place == null ? null : WeatherPlace.tryParse(place)!,
  weatherSource: source,
  usableWeatherSources: usable,
);

void main() {
  final full = _features(
    TavernFeature.values.toSet(),
    timeZone: 'Europe/London',
    place: '51.4779,-0.0015',
  );

  test('survives the wire', () {
    for (final dto in [
      full,
      _features({}, source: .arso, usable: {.arso}),
    ]) {
      final copy = FeaturesDto.fromJson(_wire(dto.toJson()));
      expect(copy, dto);
      expect(copy.hashCode, dto.hashCode);
    }
    for (final request in [
      const ChangeFeatureRequest(feature: .events, isOn: false),
      const ChangeFeatureRequest(
        feature: .takeaway,
        isOn: true,
        timeZone: 'Europe/London',
      ),
      ChangeFeatureRequest(
        feature: .weather,
        isOn: true,
        weatherPlace: WeatherPlace.tryParse('46.05,14.5'),
        weatherSource: .arso,
      ),
    ]) {
      expect(ChangeFeatureRequest.fromJson(_wire(request.toJson())), request);
    }
  });

  test('says what is missing, whether or not the venue wants it', () {
    for (final (features, feature, need)
        in <(FeaturesDto, TavernFeature, FeatureNeed?)>[
          (_features({}), .takeaway, .ordering),
          (_features({.takeaway}), .takeaway, .ordering),
          (_features({.onlineOrdering}), .takeaway, .timeZone),
          (_features({.onlineOrdering}, timeZone: 'UTC'), .takeaway, null),
          (_features({}), .reservations, .timeZone),
          (_features({}, timeZone: 'UTC'), .reservations, null),
          (_features({}), .lateChecklists, .timeZone),
          (_features({}, timeZone: 'UTC'), .lateChecklists, null),
          (_features({}), .happyHour, .timeZone),
          (_features({}, timeZone: 'UTC'), .happyHour, null),
          (_features({}), .venueCode, .orderingOrSongs),
          (_features({.onlineOrdering}), .venueCode, null),
          (_features({.songRequests}), .venueCode, null),
          (_features({}), .weather, .weatherPlace),
          (_features({}, place: '1,2'), .weather, null),
          (
            _features({}, place: '1,2', usable: {.arso}),
            .weather,
            .weatherSource,
          ),
          (_features({}), .songRequests, null),
          (_features({}), .events, null),
        ]) {
      expect(features.needOf(feature), need, reason: '$features $feature');
    }
  });

  test('is on only if it is wanted and lacks nothing', () {
    expect(TavernFeature.values.every(full.isOn), isTrue);
    expect(_features({}).isOn(.events), isFalse);
    // It comes back together with ordering.
    const ordering = TavernFeature.onlineOrdering;
    final paused = full.after(
      const ChangeFeatureRequest(feature: ordering, isOn: false),
    );
    expect(paused.isOn(.takeaway), isFalse);
    expect(paused.isOn(.venueCode), isTrue); // For the songs.
    expect(
      paused.after(const ChangeFeatureRequest(feature: ordering, isOn: true)),
      full,
    );
  });

  test('a change keeps what it does not name', () {
    final after = full.after(
      const ChangeFeatureRequest(
        feature: .takeaway,
        isOn: true,
        timeZone: 'Europe/Ljubljana',
      ),
    );
    expect(after.wanted, full.wanted);
    expect(after.timeZone, 'Europe/Ljubljana');
    expect(after.weatherPlace, full.weatherPlace);
    expect(after.weatherSource, full.weatherSource);
  });

  test('names the bad field', () {
    Matcher names(String field) => throwsA(
      isA<ArgumentError>().having((error) => error.name, 'name', field),
    );
    final json = full.toJson();
    for (final (key, value, field) in [
      ('wanted', ['frogs'], 'feature'),
      ('wanted', 'events', 'wanted'),
      ('timeZone', 1, 'timeZone'),
      ('weatherPlace', 'here', 'weatherPlace'),
      ('weatherSource', 'frogs', 'weatherSource'),
      ('usableWeatherSources', null, 'usableWeatherSources'),
    ]) {
      expect(() => FeaturesDto.fromJson({...json, key: value}), names(field));
    }
    expect(
      () => ChangeFeatureRequest.fromJson(const {'feature': 'events'}),
      names('isOn'),
    );
  });
}
