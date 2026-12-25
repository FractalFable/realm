import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as api;

/// Reads and changes what the venue has turned on. The server lets only admins
/// do that.
abstract interface class FeatureRepository {
  /// Fetches what is on.
  Future<ApiResult<api.FeaturesDto>> fetch();

  /// Turns something on or off for everybody, and returns how it is then.
  Future<ApiResult<api.FeaturesDto>> change(api.ChangeFeatureRequest request);

  /// Says when something may have changed, for everyone who is signed in. The
  /// connection lasts as long as somebody listens.
  Stream<void> changes();
}

/// Talks to the Tavern server.
final class ApiFeatureRepository implements FeatureRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiFeatureRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<api.FeaturesDto>> fetch() =>
      _api.call(api.getFeatures, const EmptyPayload());

  @override
  Future<ApiResult<api.FeaturesDto>> change(api.ChangeFeatureRequest request) =>
      _api.call(api.changeFeature, request);

  @override
  Stream<void> changes() =>
      LiveConnection(
        config: _api.config,
        path: api.liveUpdatesPath,
      ).signals.where(
        (signal) => switch (signal) {
          // Something may have changed while there was no connection.
          LiveConnected() => true,
          LiveReceived(:final event) => event.type == api.featuresChangedEvent,
          LiveLost() => false,
        },
      );
}

/// Keeps the features in memory. For tests and previews.
class FakeFeatureRepository implements FeatureRepository {
  /// Creates a fake that starts with [features].
  FakeFeatureRepository([api.FeaturesDto? features])
    : features =
          features ??
          api.FeaturesDto(
            wanted: const {.onlineOrdering, .itemOptions, .events, .trivia},
            timeZone: null,
            weatherPlace: null,
            weatherSource: .metNorway,
            usableWeatherSources: WeatherSource.values.toSet(),
          );

  /// The features now.
  api.FeaturesDto features;

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Every change that was asked for.
  final List<api.ChangeFeatureRequest> requests = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  final StreamController<void> _changes = StreamController.broadcast();

  /// Says that somebody else has changed something.
  void changeElsewhere() => _changes.add(null);

  @override
  Future<ApiResult<api.FeaturesDto>> fetch() => _answer(() => features);

  @override
  Future<ApiResult<api.FeaturesDto>> change(api.ChangeFeatureRequest request) {
    requests.add(request);
    return _answer(() => features = features.after(request));
  }

  @override
  Stream<void> changes() => _changes.stream;

  Future<ApiResult<T>> _answer<T>(T Function() change) async {
    await delay;
    return errors.isEmpty ? Ok(change()) : Err(errors.removeAt(0));
  }
}
