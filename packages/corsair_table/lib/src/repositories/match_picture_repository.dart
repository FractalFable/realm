import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart'
    hide getMatchPicture, setMatchPicture;
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// How it went with a picture for the server.
enum GivenPicture {
  given,

  /// It does not take this one.
  refused,

  /// Another try can work.
  failed,
}

/// The own pictures of the players at the table of an online match.
abstract interface class MatchPictureRepository {
  /// Gives the server the picture [id] for the player's own side.
  Future<GivenPicture> give(
    String matchId,
    MatchPictureKind kind,
    String id,
    Uint8List file,
  );

  /// The picture [id] of the player in [seat], or `null` if it does not come.
  Future<Uint8List?> fetch(
    String matchId,
    PlayerSeat seat,
    MatchPictureKind kind,
    String id,
  );
}

/// The [MatchPictureRepository] of a server.
class const ApiMatchPictureRepository(final ApiClient _api)
    implements MatchPictureRepository {
  /// A phone can be on a slow line.
  static const _timeout = Duration(minutes: 1);

  @override
  Future<GivenPicture> give(
    String matchId,
    MatchPictureKind kind,
    String id,
    Uint8List file,
  ) async => switch (await _api.call(
    protocol.setMatchPicture,
    SetMatchPictureRequest(matchId: matchId, kind: kind, id: id, file: file),
    timeout: _timeout,
  )) {
    Ok() => .given,
    Err(error: ApiError(code: .badRequest)) => .refused,
    Err() => .failed,
  };

  @override
  Future<Uint8List?> fetch(
    String matchId,
    PlayerSeat seat,
    MatchPictureKind kind,
    String id,
  ) async => (await _api.call(
    protocol.getMatchPicture,
    GetMatchPictureRequest(matchId: matchId, seat: seat, kind: kind, id: id),
    timeout: _timeout,
  )).valueOrNull?.file;
}

/// In-memory [MatchPictureRepository] for tests.
class FakeMatchPictureRepository implements MatchPictureRepository {
  /// What [give] got, in order.
  final List<(MatchPictureKind, String)> given = [];

  /// What [fetch] was asked for, in order.
  final List<(PlayerSeat, MatchPictureKind, String)> fetched = [];

  /// What [give] answers. Tests can hold it back.
  Future<GivenPicture> Function() onGive = () async => .given;

  /// What [fetch] answers. Tests can hold it back.
  Future<Uint8List?> Function(String id) onFetch = (_) async => null;

  @override
  Future<GivenPicture> give(
    String matchId,
    MatchPictureKind kind,
    String id,
    Uint8List file,
  ) {
    given.add((kind, id));
    return onGive();
  }

  @override
  Future<Uint8List?> fetch(
    String matchId,
    PlayerSeat seat,
    MatchPictureKind kind,
    String id,
  ) {
    fetched.add((seat, kind, id));
    return onFetch(id);
  }
}
