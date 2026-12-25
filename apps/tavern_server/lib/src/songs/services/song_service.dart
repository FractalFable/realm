import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/song_repository.dart';

/// Lets guests ask for songs, and staff decide about them.
class SongService(
  final SongRepository _songs, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// Asks for a song. Asking again while the table waits for it changes nothing.
  /// If [checkVenueCode] is not `null`, it gets the venue's code, and says
  /// whether the guest gave the right one.
  Future<ApiResult<void>> request(
    RequestSongRequest request, {
    ApiError? Function(VenueCode? now)? checkVenueCode,
  }) async => _announced(
    await _songs.add(
      request.tableCode,
      request.song,
      checkVenueCode: checkVenueCode,
    ),
  );

  /// What became of the songs that a guest's table wanted.
  Future<ApiResult<MySongsDto>> mine(MySongsRequest request) =>
      _songs.at(request.tableCode);

  /// What all tables want to hear.
  Future<SongRequestListDto> all() => _songs.all();

  /// Says what becomes of a song.
  Future<ApiResult<void>> setStatus(SetSongStatusRequest request) async =>
      _announced(await _songs.setStatus(request.id, request.status));

  /// Tells the others, if [result] says that something has changed.
  ApiResult<void> _announced(ApiResult<bool> result) {
    if (result.valueOrNull ?? false) {
      _onChanged?.call();
    }
    return result;
  }
}
