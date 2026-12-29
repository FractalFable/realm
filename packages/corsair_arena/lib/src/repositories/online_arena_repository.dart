import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Where the run in the online arena is.
abstract interface class OnlineArenaRepository {
  /// Whether there is an account that can have a run.
  bool get isSignedIn;

  /// Whether nobody is signed in only because the server did not answer.
  bool get isServerGone;

  /// The arena as it stands.
  Future<ApiResult<OnlineArenaDto>> load();

  /// Begins a run, unless one goes on.
  Future<ApiResult<OnlineArenaDto>> start();

  /// Takes a step in the run.
  Future<ApiResult<OnlineArenaDto>> take(ArenaStepRequest request);

  /// Looks for an opponent, or goes on with that.
  Future<ApiResult<OnlineArenaDto>> find();

  /// Stops looking for an opponent.
  Future<ApiResult<OnlineArenaDto>> stop();
}

/// Asks the Corsair server.
final class ApiOnlineArenaRepository implements OnlineArenaRepository {
  /// Creates one that calls these functions each time.
  const ApiOnlineArenaRepository(
    this._api, {
    required this._isSignedIn,
    required this._isServerGone,
  });

  final ApiClient _api;
  final bool Function() _isSignedIn;
  final bool Function() _isServerGone;

  @override
  bool get isSignedIn => _isSignedIn();

  @override
  bool get isServerGone => _isServerGone();

  @override
  Future<ApiResult<OnlineArenaDto>> load() =>
      _api.call(getOnlineArena, const EmptyPayload());

  @override
  Future<ApiResult<OnlineArenaDto>> start() =>
      _api.call(startOnlineArena, const EmptyPayload());

  @override
  Future<ApiResult<OnlineArenaDto>> take(ArenaStepRequest request) =>
      _api.call(takeArenaStep, request);

  @override
  Future<ApiResult<OnlineArenaDto>> find() =>
      _api.call(findArenaOpponent, const EmptyPayload());

  @override
  Future<ApiResult<OnlineArenaDto>> stop() =>
      _api.call(stopFindingArenaOpponent, const EmptyPayload());
}

/// Answers with [answer]. For tests, previews, and an app without a server.
class FakeOnlineArenaRepository implements OnlineArenaRepository {
  /// Creates one in which nobody [isSignedIn], unless it says so.
  FakeOnlineArenaRepository({this.isSignedIn = false, this.answer});

  @override
  bool isSignedIn;

  @override
  bool isServerGone = false;

  /// Gets the name of the call, such as `find`, and the step if it is one.
  Future<ApiResult<OnlineArenaDto>> Function(
    String call,
    ArenaStepRequest? step,
  )?
  answer;

  /// The calls so far.
  final List<String> calls = [];

  Future<ApiResult<OnlineArenaDto>> _answer(
    String call, [
    ArenaStepRequest? step,
  ]) async {
    calls.add(call);
    return await answer?.call(call, step) ?? const Ok(OnlineArenaDto());
  }

  @override
  Future<ApiResult<OnlineArenaDto>> load() => _answer('load');

  @override
  Future<ApiResult<OnlineArenaDto>> start() => _answer('start');

  @override
  Future<ApiResult<OnlineArenaDto>> take(ArenaStepRequest request) =>
      _answer('take', request);

  @override
  Future<ApiResult<OnlineArenaDto>> find() => _answer('find');

  @override
  Future<ApiResult<OnlineArenaDto>> stop() => _answer('stop');
}
