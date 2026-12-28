import 'package:corsair_protocol/corsair_protocol.dart'
    hide getReplay, setCheckpoint;
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// What the server keeps of a match between people for later.
abstract interface class MatchReplayRepository {
  /// Marks the table after [sequence] in the player's own match [matchId].
  Future<ApiResult<EmptyPayload>> setCheckpoint(String matchId, int sequence);

  /// The replay of [matchId] with the player's own checkpoints. The server gives
  /// it only once the match is over, because it has the cards of both players.
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId);
}

/// The [MatchReplayRepository] of a server.
class const ApiMatchReplayRepository(final ApiClient _api)
    implements MatchReplayRepository {
  @override
  Future<ApiResult<EmptyPayload>> setCheckpoint(String matchId, int sequence) =>
      _api.call(
        protocol.setCheckpoint,
        SetCheckpointRequest(matchId: matchId, sequence: sequence),
      );

  @override
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId) =>
      _api.call(protocol.getReplay, GetReplayRequest(matchId: matchId));
}

/// In-memory [MatchReplayRepository] for tests.
class FakeMatchReplayRepository implements MatchReplayRepository {
  /// What was marked, as match and sequence.
  final List<(String, int)> checkpoints = [];

  /// What [setCheckpoint] answers. Tests can hold it back.
  Future<ApiResult<EmptyPayload>> Function() onSet = () async =>
      const Ok(EmptyPayload());

  /// What [getReplay] answers. Tests can hold it back.
  Future<ApiResult<MatchReplayResponse>> Function(String matchId) onGet = (
    _,
  ) async => Err(ApiError(code: .notFound, message: 'Match not found.'));

  @override
  Future<ApiResult<EmptyPayload>> setCheckpoint(String matchId, int sequence) {
    checkpoints.add((matchId, sequence));
    return onSet();
  }

  @override
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId) =>
      onGet(matchId);
}
