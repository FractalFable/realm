import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Asks the staff for songs.
abstract interface class SongRepository {
  /// Fetches what became of the songs that a table wanted, newest first.
  Future<ApiResult<MySongsDto>> mine(TableCode table);

  /// Asks for a song. Sending the same one again is fine.
  Future<ApiResult<void>> ask(RequestSongRequest request);
}

/// Talks to the Tavern server.
final class ApiSongRepository implements SongRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiSongRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<MySongsDto>> mine(TableCode table) =>
      _api.call(getMySongs, MySongsRequest(table));

  @override
  Future<ApiResult<void>> ask(RequestSongRequest request) =>
      _api.call(requestSong, request);
}

/// Keeps the songs of one table in memory. For tests and previews.
class FakeSongRepository implements SongRepository {
  /// Creates a fake that starts with [songs].
  FakeSongRepository([List<MySongDto> songs = const []]) : songs = [...songs];

  /// The songs now, newest first.
  final List<MySongDto> songs;

  /// What guests have sent.
  final List<RequestSongRequest> sent = [];

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the songs were fetched.
  int fetches = 0;

  Future<ApiResult<T>> _answer<T>(T value) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(value) : Err(error);
  }

  @override
  Future<ApiResult<MySongsDto>> mine(TableCode table) {
    fetches++;
    return _answer(MySongsDto(songs));
  }

  @override
  Future<ApiResult<void>> ask(RequestSongRequest request) {
    sent.add(request);
    if (errors.isEmpty) {
      songs.insert(0, MySongDto(song: request.song, status: .waiting));
    }
    return _answer(null);
  }
}
