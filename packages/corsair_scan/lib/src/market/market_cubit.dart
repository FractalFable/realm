// realm-allow-unused-file: the next PR adds the screen that uses it

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_web_worker/background.dart';

import '../reading/scan_job.dart';
import '../reading/start_scan.dart';
import 'market_comparison.dart';
import 'market_state.dart';

/// Reads the player's screenshots of Cardmarket, and keeps what they correct.
/// It lives as long as the app, so that nothing is lost on other pages.
class MarketCubit extends Cubit<MarketState> {
  MarketCubit({this._startScan = startMarketScan}) : super(const MarketState());

  final StartMarketScan _startScan;

  /// Files that wait for a thread.
  final List<({int id, Uint8List bytes, CardCatalog catalog})> _waiting = [];
  final Map<int, void Function()> _stops = {};

  /// What was read already, to see when the player adds a file twice.
  final Map<int, Uint8List> _files = {};
  final Map<int, ui.Image> _pictures = {};
  int _running = 0;
  int _nextId = 0;

  /// Each thread holds a whole picture, so there are never many.
  static final int _most = math.max(1, math.min(3, processorCount - 1));

  static const _noPicture = 'This file is not a picture that can be read here.';

  /// Adds the picture in the file [bytes], which is `null` if the file could not
  /// be read. Its cards are those of [catalog].
  void add(Uint8List? bytes, CardCatalog catalog) {
    final id = _nextId++;
    if (bytes == null) {
      return _put(ShotFailed(id: id, problem: _noPicture));
    }
    if (_files.values.any((file) => listEquals(file, bytes))) {
      return _put(
        ShotFailed(id: id, problem: 'This screenshot is here already.'),
      );
    }
    _files[id] = bytes;
    _waiting.add((id: id, bytes: bytes, catalog: catalog));
    _put(ShotReading(id: id));
    _startNext();
  }

  void _startNext() {
    while (_running < _most && _waiting.isNotEmpty) {
      final (:id, :bytes, :catalog) = _waiting.removeAt(0);
      _running++;
      unawaited(
        _read(id, bytes, catalog).whenComplete(() {
          _running--;
          _stops.remove(id);
          if (!isClosed) _startNext();
        }),
      );
    }
  }

  bool _isGone(int id) => isClosed || !state.shots.any((shot) => shot.id == id);

  Future<void> _read(int id, Uint8List bytes, CardCatalog catalog) async {
    final picture = await openPicture(bytes, longest: MarketReader.longestSide);
    if (_isGone(id)) return picture?.dispose();
    if (picture == null) return _fail(id, _noPicture);
    _pictures[id] = picture;
    try {
      final rgba = await pixelsOf(picture);
      if (_isGone(id)) return;
      if (rgba == null) return _fail(id, _noPicture);
      final scan = _startScan(
        ScanJob(
          width: picture.width,
          height: picture.height,
          rgba: rgba,
          cards: ScanJob.cardsAsText(catalog),
          deckSize: null,
          prints: null,
          isMarket: true,
        ),
      );
      _stops[id] = scan.stop;
      final page = await scan.page;
      if (_isGone(id)) return;
      if (page == null) {
        return _fail(
          id,
          'No order and no wants list was found in this picture.',
        );
      }
      _put(ShotReady(id: id, picture: picture, page: page));
    } on Object catch (error, trace) {
      if (_isGone(id)) return;
      addError(error, trace);
      _fail(id, 'Something went wrong while reading this picture.');
    }
  }

  void _fail(int id, String problem) {
    _forget(id);
    _put(ShotFailed(id: id, problem: problem));
  }

  /// Adds [shot], or puts it in the place of the one with its ID.
  void _put(MarketShot shot) {
    final shots = [...state.shots];
    final at = shots.indexWhere((other) => other.id == shot.id);
    at < 0 ? shots.add(shot) : shots[at] = shot;
    _show(shots);
  }

  void _show(List<MarketShot> shots, {bool? isShared, List<int>? order}) =>
      emit(
        MarketState(
          shots: List.unmodifiable(shots),
          isShared: isShared ?? state.isShared,
          order: order ?? state.order,
        ),
      );

  void _forget(int id) {
    _stops.remove(id)?.call();
    _files.remove(id);
    _waiting.removeWhere((waiting) => waiting.id == id);
    // A frame that is being drawn may still need it.
    if (_pictures.remove(id) case final picture?) {
      scheduleMicrotask(picture.dispose);
    }
  }

  /// Takes the screenshots with these [ids] away.
  void remove(Iterable<int> ids) {
    final gone = ids.toSet();
    _show([
      for (final shot in state.shots)
        if (!gone.contains(shot.id)) shot,
    ]);
    gone.forEach(_forget);
  }

  /// Takes everything away.
  void clear() => remove([for (final shot in state.shots) shot.id]);

  /// Says whether one set of cards is enough for all lists.
  void setShared({required bool isShared}) =>
      _show(state.shots, isShared: isShared);

  /// The orders and wants lists in the screenshots, in the player's order.
  List<MarketGroup> get groups => groupShots(state.shots, order: state.order);

  /// Moves [list] before [other], so that it gets the ordered cards first.
  void moveBefore(MarketGroup list, MarketGroup other) {
    final moved = list.shots.first;
    _show(
      state.shots,
      order: [
        for (final group in groups) ...[
          if (group.shots.first == other.shots.first) moved,
          if (group.shots.first != moved) group.shots.first,
        ],
      ],
    );
  }

  /// Says what the row at [place] really is. `null` takes it away.
  void correct(RowPlace place, MarketRow? row) => _change(
    place.shot,
    (shot) => ShotReady(
      id: shot.id,
      picture: shot.picture,
      page: shot.page,
      fixes: {...shot.fixes, place.index: row},
      added: shot.added,
    ),
  );

  /// Adds a row that was not read to the end of [group].
  void addRow(MarketGroup group, MarketRow row) => _change(
    group.shots.last,
    (shot) => ShotReady(
      id: shot.id,
      picture: shot.picture,
      page: shot.page,
      fixes: shot.fixes,
      added: [...shot.added, row],
    ),
  );

  void _change(int id, ShotReady Function(ShotReady shot) change) {
    for (final shot in state.shots.whereType<ShotReady>()) {
      if (shot.id == id) return _put(change(shot));
    }
  }

  @override
  Future<void> close() {
    for (final stop in _stops.values) {
      stop();
    }
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    return super.close();
  }
}
