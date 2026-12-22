import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Where the apps get the venue's details.
abstract interface class VenueRepository {
  /// Fetches the branding and what the venue offers.
  Future<ApiResult<VenueBootstrap>> fetchBootstrap();
}

/// Fetches the details from the Tavern server.
final class ApiVenueRepository implements VenueRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiVenueRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<VenueBootstrap>> fetchBootstrap() =>
      _api.call(getVenueBootstrap, const EmptyPayload());
}

/// Answers with [bootstraps] in order, repeating the last one. For tests.
final class FakeVenueRepository implements VenueRepository {
  /// Creates a fake with at least one result.
  FakeVenueRepository({required this.bootstraps});

  /// The bootstrap answers still to give.
  final List<Future<ApiResult<VenueBootstrap>>> bootstraps;

  @override
  Future<ApiResult<VenueBootstrap>> fetchBootstrap() =>
      bootstraps.length > 1 ? bootstraps.removeAt(0) : bootstraps.single;
}
