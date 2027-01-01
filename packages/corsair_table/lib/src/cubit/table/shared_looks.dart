part of '../table_cubit.dart';

/// How the sides of an online match look to the others at the table.
mixin _SharedLooks on _TableSession {
  static const _maxPictureTries = 3;

  /// Where the viewer sits in an online match whose server takes looks. `null`
  /// at every other table, and without a connection.
  PlayerSeat? get _lookSeat => _lookTable?.projectedState.viewer.seat;
  TableActive? get _lookTable => switch (state) {
    final TableActive table
        when table.mode == .online &&
            !isClosed &&
            _looks != null &&
            !_reconnecting =>
      table,
    _ => null,
  };

  @override
  void _updateLooks() {
    _tellLook();
    _fetchPictures();
  }

  /// Tells everybody at the table of an online match how the side of the player
  /// looks, unless they know. An older server cannot take it. A picture of their
  /// own is told once the server has it.
  void _tellLook() {
    final repository = _onlineRepository;
    final looks = _playerLooks;
    final table = _lookTable?.projectedState;
    final seat = table?.viewer.seat;
    if (repository == null || looks == null || table == null || seat == null) {
      return;
    }
    if (_toldLook == null) {
      // What it still has from before the connection was lost. Only now: later,
      // it can be from another window of the player, and the two would go on
      // correcting each other.
      for (final kind in MatchPictureKind.values) {
        if (_looks?[seat]?.pictureOf(kind) case final picture?) {
          _givenPictures[kind] = picture.id;
        }
      }
    }
    final shown = looks.shownToOthers(table.boardOf(seat).leader.cardId);
    final look = shown.withPictures((kind, id) => _givenPictures[kind] == id);
    if (look != _toldLook) {
      _toldLook = look;
      // Without a connection, the next one says it.
      repository.send(SetMatchLookMessage(look: look)).ignore();
    }
    for (final kind in MatchPictureKind.values) {
      if (shown.pictureOf(kind) case final picture?
          when _givenPictures[kind] != picture.id &&
              (_giveTries[picture.id] ?? 0) < _maxPictureTries) {
        unawaited(_givePicture(kind, picture.id));
        return; // One after another.
      }
    }
  }

  Future<void> _givePicture(MatchPictureKind kind, String id) async {
    final pictures = _matchPictures;
    final matchId = _activeMatchId;
    if (pictures == null || matchId == null || _isGivingPicture) return;
    _isGivingPicture = true;
    final connection = _givenPictures;
    var result = GivenPicture.failed;
    try {
      final file = await _playerLooks?.fileForOthers(id, kind);
      result = file == null
          ? .refused
          : await pictures.give(matchId, kind, id, file);
    } on Exception {
      // Then it stays with a plain side.
    } finally {
      _isGivingPicture = false;
    }
    // Another connection can have another server, and begins anew.
    if (identical(connection, _givenPictures)) {
      switch (result) {
        case .given:
          _givenPictures[kind] = id;
          _giveTries.remove(id);
        case .refused:
          _giveTries[id] = _maxPictureTries;
        case .failed:
          _giveTries.update(id, (tries) => tries + 1, ifAbsent: () => 1);
          // The next move tries again, and not at once.
          return;
      }
    }
    _tellLook();
  }

  /// Another window of the player can have put its picture in the place of one
  /// that this one gave. Then the server leaves it out of the look, and gets it
  /// once more.
  void _checkGivenPictures() {
    final told = _toldLook;
    final seat = _lookSeat;
    final own = _looks?[seat];
    if (told == null || own == null || own == told) return;
    // Another look is that of the other window, which counts.
    if (own != told.withPictures((kind, id) => own.pictureOf(kind)?.id == id)) {
      return;
    }
    for (final kind in MatchPictureKind.values) {
      if (told.pictureOf(kind) case final picture?
          when own.pictureOf(kind) == null && _lostPictures.add(picture.id)) {
        _givenPictures.remove(kind);
      }
    }
  }

  /// Gets the pictures of the others at the table, if the player wants to see
  /// them.
  void _fetchPictures() {
    final looks = _looks;
    final table = state;
    if (looks == null ||
        table is! TableActive ||
        table.mode != .online ||
        !(_playerLooks?.look.showsOthersPictures ?? true)) {
      return;
    }
    for (final MapEntry(key: seat, value: look) in looks.entries) {
      if (seat == table.projectedState.viewer.seat) continue;
      for (final kind in MatchPictureKind.values) {
        if (look.pictureOf(kind) case final picture?
            when !_lookPictures.containsKey(lookPictureKey(seat, picture.id))) {
          unawaited(_fetchPicture(seat, kind, picture.id));
        }
      }
    }
  }

  Future<void> _fetchPicture(
    PlayerSeat seat,
    MatchPictureKind kind,
    String id,
  ) async {
    final pictures = _matchPictures;
    final matchId = _activeMatchId;
    final key = lookPictureKey(seat, id);
    final tries = _pictureTries;
    final before = tries[key] ?? 0;
    // Each move asks again for one that did not come, but not forever.
    if (pictures == null ||
        matchId == null ||
        before >= _maxPictureTries ||
        !_comingPictures.add(key)) {
      return;
    }
    tries[key] = before + 1;
    final generation = _reconnectGeneration;
    Uint8List? file;
    try {
      file = await pictures.fetch(matchId, seat, kind, id);
    } on Exception {
      // The side stays plain.
    }
    if (isClosed || generation != _reconnectGeneration) return;
    _comingPictures.remove(key);
    if (file == null) return;
    // Those that nobody has any more only take room.
    final used = {
      for (final MapEntry(key: seat, value: look) in {...?_looks}.entries)
        for (final kind in MatchPictureKind.values)
          if (look.pictureOf(kind) case final picture?)
            lookPictureKey(seat, picture.id),
    };
    _lookPictures = {
      for (final MapEntry(:key, :value) in _lookPictures.entries)
        if (used.contains(key)) key: value,
      key: file,
    };
    if (state case final TableActive table when table.mode == .online) {
      emit(table.copyWith(lookPictures: _lookPictures));
    }
  }

  /// Another connection can lead to another server.
  void _forgetToldLook() {
    _looks = _toldLook = null;
    _givenPictures = {};
    _giveTries = {};
    _lostPictures.clear();
    _pictureTries = {};
  }
}
