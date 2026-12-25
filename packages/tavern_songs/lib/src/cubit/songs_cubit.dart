import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/song_repository.dart';

/// Whether a guest can ask for songs.
@immutable
sealed class SongsState {
  const SongsState();
}

/// Nobody knows yet.
final class SongsLoading extends SongsState {
  /// Creates a loading state.
  const SongsLoading();
}

/// The scanned code belongs to no table, so the guest cannot ask.
final class SongsNoTable extends SongsState {
  /// Creates the state.
  const SongsNoTable();
}

/// The guest can ask.
final class SongsReady extends SongsState {
  /// Creates a ready state.
  SongsReady({
    List<MySongDto> songs = const [],
    this.isSending = false,
    this.refusal,
  }) : songs = List.unmodifiable(songs);

  /// What the table has asked for, newest first, as far as the app knows.
  final List<MySongDto> songs;

  /// Whether a song is on its way to the staff.
  final bool isSending;

  /// Why the last song did not get there, until the guest asks again.
  final ApiError? refusal;

  @override
  bool operator ==(Object other) =>
      other is SongsReady &&
      listEquals(other.songs, songs) &&
      other.isSending == isSending &&
      other.refusal == refusal;

  @override
  int get hashCode => Object.hash(Object.hashAll(songs), isSending, refusal);
}

/// Asks for songs from the guest's table. While one is waiting, it looks every
/// [interval] what became of it.
class SongsCubit extends Cubit<SongsState> {
  /// Creates a cubit for the scanned [tableCode], which can be damaged; call
  /// [refresh]. With [needsVenueCode], guests have to give the venue's code.
  SongsCubit(
    this._repository, {
    required String tableCode,
    this._needsVenueCode = false,
    this.interval = const Duration(seconds: 30),
  }) : _table = _parse(tableCode),
       super(const SongsLoading());

  final SongRepository _repository;
  final TableCode? _table;

  /// How long to wait between two questions.
  final Duration interval;

  /// Whether the guest has to give the code that they can read in the venue. The
  /// server can say so later than the app has learned it.
  bool get needsVenueCode => _needsVenueCode;
  bool _needsVenueCode;

  /// What the guest typed as that code. It stays for the next song.
  String venueCode = '';

  Timer? _next;
  int _latest = 0;

  /// Asks the server for the table's songs. If it cannot be reached, the last
  /// ones stay.
  Future<void> refresh() async {
    _next?.cancel();
    final table = _table;
    if (table == null) {
      return _stop();
    }
    final request = ++_latest;
    final result = await _repository.mine(table);
    if (isClosed || request != _latest) {
      return;
    }
    if (result.errorOrNull?.code == .notFound) {
      return _stop();
    }
    if (result is Err && state is SongsNoTable) {
      return; // Nothing says that the code is good again.
    }
    final old = _ready;
    final songs = result.valueOrNull?.songs ?? old.songs;
    emit(
      SongsReady(songs: songs, isSending: old.isSending, refusal: old.refusal),
    );
    if (songs.any((song) => song.status == .waiting)) {
      _next?.cancel();
      _next = Timer(interval, () => unawaited(refresh()));
    }
  }

  /// Asks for the song [title] by [artist], which can be blank. Returns whether
  /// the staff got it. Does nothing if a text cannot be sent, or while another
  /// song is on its way.
  Future<bool> ask({required String title, required String artist}) async {
    final table = _table;
    final song = songFrom(title: title, artist: artist);
    final proof = needsVenueCode ? VenueCode.tryParse(venueCode) : null;
    if (table == null ||
        song == null ||
        needsVenueCode && proof == null ||
        state is! SongsReady ||
        _ready.isSending) {
      return false;
    }
    emit(SongsReady(songs: _ready.songs, isSending: true));
    final result = await _repository.ask(
      RequestSongRequest(tableCode: table, song: song, venueCode: proof),
    );
    final error = result.errorOrNull;
    if (error?.fieldErrors.containsKey('venueCode') ?? false) {
      _needsVenueCode = true;
    }
    // A refresh may have learned meanwhile that there is no table.
    if (isClosed || state is SongsNoTable) {
      return result.isOk;
    }
    if (error?.code == .notFound) {
      _stop();
      return false;
    }
    final songs = _ready.songs;
    emit(
      SongsReady(
        songs: [
          // Before the server lists it, and also if that question gets lost.
          if (error == null && !songs.any((old) => _isWaitingFor(old, song)))
            MySongDto(song: song, status: .waiting),
          ...songs,
        ],
        refusal: error,
      ),
    );
    // Also after an error: the song may have arrived all the same.
    unawaited(refresh());
    return result.isOk;
  }

  /// There is no table. Answers to earlier questions count no more.
  void _stop() {
    _next?.cancel();
    _latest++;
    emit(const SongsNoTable());
  }

  /// Forgets why the last song did not get there, such as when the guest comes
  /// back later.
  void forgetRefusal() {
    if (state case SongsReady(:final songs, :final isSending, refusal: _?)) {
      emit(SongsReady(songs: songs, isSending: isSending));
    }
  }

  /// Whether [old] waits already, and is the same as [song] for the server.
  static bool _isWaitingFor(MySongDto old, SongDto song) =>
      old.status == .waiting &&
      old.song.title.toLowerCase() == song.title.toLowerCase() &&
      old.song.artist?.toLowerCase() == song.artist?.toLowerCase();

  /// The song that a guest typed, or `null` if it has no title or a text cannot
  /// be sent like that.
  static SongDto? songFrom({required String title, required String artist}) {
    final goodTitle = normalizeSongText(title);
    final goodArtist = normalizeSongText(artist);
    return goodTitle == null || goodArtist == null && artist.trim().isNotEmpty
        ? null
        : SongDto(title: goodTitle, artist: goodArtist);
  }

  SongsReady get _ready => switch (state) {
    final SongsReady ready => ready,
    _ => SongsReady(),
  };

  static TableCode? _parse(String code) {
    try {
      return TableCode(value: code);
      // Realm's validation reports a bad value this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }
}
