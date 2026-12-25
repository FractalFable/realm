import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Asks the server how it is doing. The server tells only admins.
abstract interface class HealthRepository {
  /// Fetches how everything is doing now.
  Future<ApiResult<ServerHealthDto>> fetch();
}

/// Talks to the Tavern server.
final class ApiHealthRepository implements HealthRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiHealthRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ServerHealthDto>> fetch() =>
      _api.call(getServerHealth, const EmptyPayload());
}

/// Answers from memory. For tests and previews.
class FakeHealthRepository implements HealthRepository {
  /// Creates a fake that answers with [health].
  FakeHealthRepository(this.health);

  /// How everything is doing.
  ServerHealthDto health;

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  @override
  Future<ApiResult<ServerHealthDto>> fetch() async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final answer = health;
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }
}
