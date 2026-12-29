import 'package:corsair_protocol/corsair_protocol.dart'
    hide getSharedMatch, shareMatchPath;
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:web_socket/web_socket.dart';

import '../repositories/match_repository.dart';

/// The matches that run on the devices of players while others watch.
abstract interface class SharedMatchRepository {
  /// What is needed to open the table of [matchId].
  Future<ApiResult<SharedMatchSetup>> getSetup(String matchId);

  /// Opens the connection on which this device shares its match [matchId]. It
  /// takes a `ShareMessage` and says a `WatchersMessage`.
  Future<WebSocket> openShare(String matchId);

  /// A connection of its own for the table of a match to watch. The own match
  /// can begin while that table still closes, and closing disconnects.
  MatchSessionRepository newWatchConnection();
}

/// The [SharedMatchRepository] of a server.
class const ApiSharedMatchRepository(
  final ApiClient _api,
  final ClientEndpointConfig _config, {
  required final Future<WebSocket> Function(Uri url) _connect,

  /// As in [WebSocketMatchRepository].
  final Future<void> Function()? _beforeWatching,
}) implements SharedMatchRepository {
  @override
  Future<ApiResult<SharedMatchSetup>> getSetup(String matchId) => _api.call(
    protocol.getSharedMatch,
    GetSharedMatchRequest(matchId: matchId),
  );

  @override
  Future<WebSocket> openShare(String matchId) {
    final url = _config.endpoint(protocol.shareMatchPath(matchId));
    return _connect(url.replace(scheme: url.isScheme('https') ? 'wss' : 'ws'));
  }

  @override
  MatchSessionRepository newWatchConnection() => WebSocketMatchRepository(
    _config,
    beforeConnect: _beforeWatching,
    connectSocket: _connect,
  );
}

/// In-memory [SharedMatchRepository] for tests.
class FakeSharedMatchRepository implements SharedMatchRepository {
  /// What [getSetup] answers.
  final Map<String, SharedMatchSetup> setups = {};

  /// What [openShare] gives. Tests hold the other end.
  Future<WebSocket> Function(String matchId) onOpen = (_) async =>
      throw WebSocketException('There is no server.');

  @override
  Future<ApiResult<SharedMatchSetup>> getSetup(String matchId) async =>
      switch (setups[matchId]) {
        final setup? => Ok(setup),
        null => Err(ApiError(code: .notFound, message: 'This match is over.')),
      };

  @override
  Future<WebSocket> openShare(String matchId) => onOpen(matchId);

  /// What [newWatchConnection] gives.
  MatchSessionRepository Function() onWatch = FakeMatchSessionRepository.new;

  @override
  MatchSessionRepository newWatchConnection() => onWatch();
}
