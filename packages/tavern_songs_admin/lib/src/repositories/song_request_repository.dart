import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads which songs guests want to hear, and decides about them.
abstract interface class SongRequestRepository {
  /// Fetches the requests that still count, oldest first.
  Future<ApiResult<SongRequestListDto>> fetch();

  /// Says what becomes of the request with this [id].
  Future<ApiResult<void>> setStatus(String id, SongRequestStatus status);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiSongRequestRepository implements SongRequestRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiSongRequestRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<SongRequestListDto>> fetch() =>
      _api.call(getSongRequests, const EmptyPayload());

  @override
  Future<ApiResult<void>> setStatus(String id, SongRequestStatus status) =>
      _api.call(setSongStatus, SetSongStatusRequest(id: id, status: status));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps the requests in memory. For tests and previews.
class FakeSongRequestRepository implements SongRequestRepository {
  /// Creates a fake that starts with [requests].
  FakeSongRequestRepository([List<SongRequestDto> requests = const []])
    : requests = [...requests];

  /// The requests now.
  final List<SongRequestDto> requests;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the requests were fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// A guest asks for a song.
  void arrive(SongRequestDto request) {
    requests.add(request);
    announce(songsChangedEvent);
  }

  /// Sends an event of this [type] to whoever listens.
  void announce(String type) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: type, occurredAt: DateTime.now()),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T value) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(value) : Err(error);
  }

  @override
  Future<ApiResult<SongRequestListDto>> fetch() {
    fetches++;
    return _answer(SongRequestListDto(requests));
  }

  @override
  Future<ApiResult<void>> setStatus(String id, SongRequestStatus status) {
    final index = requests.indexWhere((request) => request.id == id);
    if (errors.isEmpty && index >= 0) {
      final SongRequestDto(:song, :table, :requestedAt) = requests[index];
      requests[index] = SongRequestDto(
        id: id,
        song: song,
        status: status,
        table: table,
        requestedAt: requestedAt,
      );
    }
    return _answer(null);
  }

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
