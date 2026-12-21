import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Where the menu screen gets the menu.
abstract interface class MenuRepository {
  /// Fetches the current menu.
  Future<ApiResult<MenuDto>> fetch();
}

/// Fetches the menu from the Tavern server.
final class ApiMenuRepository implements MenuRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiMenuRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<MenuDto>> fetch() =>
      _api.call(getMenu, const EmptyPayload());
}

/// Answers with [results] in order, repeating the last one. For tests.
final class FakeMenuRepository implements MenuRepository {
  /// Creates a fake with at least one result.
  FakeMenuRepository(this.results);

  /// The answers still to give.
  final List<Future<ApiResult<MenuDto>>> results;

  @override
  Future<ApiResult<MenuDto>> fetch() =>
      results.length > 1 ? results.removeAt(0) : results.single;
}
