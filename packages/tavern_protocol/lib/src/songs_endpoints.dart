import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'songs.dart';

/// `POST /api/v1/songs`: a guest asks for a song. Anyone who has the table's
/// code can call this, and the venue's code if it wants one. A song that the
/// table waits for already is not added again. All of these exist only if the
/// venue takes song requests.
///
/// It answers with a conflict if the table waits for [maxWaitingSongs] others.
const requestSong = Endpoint<RequestSongRequest, EmptyPayload>.post(
  '/api/v1/songs',
  requiresAuth: false,
  decodeRequest: RequestSongRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/songs/mine`: what became of the songs that a guest's table
/// wanted. The code is in the body to keep it out of access logs.
const getMySongs = Endpoint<MySongsRequest, MySongsDto>.post(
  '/api/v1/songs/mine',
  requiresAuth: false,
  decodeRequest: MySongsRequest.fromJson,
  encodeRequest: _encodeMine,
  decodeResponse: MySongsDto.fromJson,
  encodeResponse: _encodeMySongs,
);

/// `GET /api/v1/songs/requests`: what all tables want to hear. This and the one
/// below are for everyone who is signed in.
const getSongRequests = Endpoint<EmptyPayload, SongRequestListDto>.get(
  '/api/v1/songs/requests',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: SongRequestListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/songs/status`: says that a song was played, that it will not
/// be, or that it waits after all.
const setSongStatus = Endpoint<SetSongStatusRequest, EmptyPayload>.post(
  '/api/v1/songs/status',
  decodeRequest: SetSongStatusRequest.fromJson,
  encodeRequest: _encodeStatus,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeRequest(RequestSongRequest value) => value.toJson();

Map<String, Object?> _encodeMine(MySongsRequest value) => value.toJson();

Map<String, Object?> _encodeMySongs(MySongsDto value) => value.toJson();

Map<String, Object?> _encodeList(SongRequestListDto value) => value.toJson();

Map<String, Object?> _encodeStatus(SetSongStatusRequest value) =>
    value.toJson();
