import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Where the results of the player's matches are.
abstract interface class ResultRepository {
  /// Whether there is an account to ask about in [online].
  bool get isSignedIn;

  /// Whether nobody is signed in only because the server did not answer.
  bool get isServerGone;

  /// The matches against the bot on this device.
  List<PlayedResult> onDevice();

  /// The matches against people, which the server keeps.
  Future<ApiResult<List<PlayedResult>>> online();
}

/// Asks the Corsair server, and the app for what is on the device.
final class ApiResultRepository implements ResultRepository {
  /// Creates one that calls these functions each time.
  const ApiResultRepository(
    this._api, {
    required this._onDevice,
    required this._isSignedIn,
    required this._isServerGone,
  });

  final ApiClient _api;
  final List<PlayedResult> Function() _onDevice;
  final bool Function() _isSignedIn;
  final bool Function() _isServerGone;

  @override
  bool get isSignedIn => _isSignedIn();

  @override
  bool get isServerGone => _isServerGone();

  @override
  List<PlayedResult> onDevice() => _onDevice();

  @override
  Future<ApiResult<List<PlayedResult>>> online() async => (await _api.call(
    listMatchResults,
    const EmptyPayload(),
  )).map((answer) => answer.results);
}

/// Keeps results in memory. For tests, previews, and an app without a server.
final class FakeResultRepository implements ResultRepository {
  /// Starts with these results. Without [onlineResults], nobody is signed in.
  FakeResultRepository({
    List<PlayedResult> Function()? onDevice,
    this.onlineResults,
  }) : _onDevice = onDevice ?? (() => const []);

  final List<PlayedResult> Function() _onDevice;

  /// What the server has, or `null` if nobody is signed in.
  List<PlayedResult>? onlineResults;

  @override
  bool isServerGone = false;

  /// The answer of the server instead, if it is there.
  ApiError? error;

  /// Waited for before the next answer.
  Future<void>? delay;

  @override
  bool get isSignedIn => onlineResults != null;

  @override
  List<PlayedResult> onDevice() => _onDevice();

  @override
  Future<ApiResult<List<PlayedResult>>> online() async {
    final answer = switch (error) {
      final error? => Err<List<PlayedResult>, ApiError>(error),
      null => Ok<List<PlayedResult>, ApiError>(onlineResults ?? const []),
    };
    await delay;
    return answer;
  }
}
