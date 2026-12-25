import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Where the apps get the venue's details.
abstract interface class VenueRepository {
  /// Fetches the branding and what the venue offers. An uploaded logo is at the
  /// address in the branding.
  Future<ApiResult<VenueBootstrap>> fetchBootstrap();

  /// Fetches when the venue is open.
  Future<ApiResult<OpeningHoursDto>> fetchOpeningHours();
}

/// Fetches the details from the Tavern server.
final class ApiVenueRepository implements VenueRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiVenueRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<VenueBootstrap>> fetchBootstrap() async {
    final result = await _api.call(getVenueBootstrap, const EmptyPayload());
    return result.map(
      (bootstrap) => bootstrap.copyWith(
        branding: bootstrap.brandingAt(_api.config.endpoint),
      ),
    );
  }

  @override
  Future<ApiResult<OpeningHoursDto>> fetchOpeningHours() =>
      _api.call(getOpeningHours, const EmptyPayload());
}

/// Answers with the given results in order, repeating the last one. For tests.
final class FakeVenueRepository implements VenueRepository {
  /// Creates a fake. A list may stay empty if the test never asks for it.
  FakeVenueRepository({
    this.bootstraps = const [],
    this.openingHours = const [],
  });

  /// The bootstrap answers still to give.
  final List<Future<ApiResult<VenueBootstrap>>> bootstraps;

  /// The opening hours answers still to give.
  final List<Future<ApiResult<OpeningHoursDto>>> openingHours;

  @override
  Future<ApiResult<VenueBootstrap>> fetchBootstrap() => _next(bootstraps);

  @override
  Future<ApiResult<OpeningHoursDto>> fetchOpeningHours() => _next(openingHours);

  static T _next<T>(List<T> results) =>
      results.length > 1 ? results.removeAt(0) : results.single;
}
