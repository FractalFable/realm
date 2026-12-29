import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/arena_store.dart';
import 'arena_game.dart';
import 'arena_state.dart';

/// Leads the player through a run and keeps it after every step.
class ArenaCubit extends Cubit<ArenaState> implements ArenaGame {
  /// Creates an [ArenaCubit] that goes on with the run in `store`. [newSeed]
  /// decides everything that a run leaves to chance.
  ArenaCubit({
    required this.engine,
    required this._store,
    int Function()? newSeed,
  }) : _newSeed = newSeed ?? _randomSeed,
       super(const ArenaUnavailable()) {
    _open();
  }

  static int _randomSeed() => Random().nextInt(0x7FFFFFFF);

  @override
  final ArenaEngine engine;

  final ArenaStore _store;
  final int Function() _newSeed;

  /// What the device had when this tab last looked, to notice when another one
  /// goes on with the run or starts a new one.
  ArenaRun? _kept;

  /// The run that goes on. Unlike [state] it changes after [close], too.
  ArenaRun? _run;

  /// The best result, also if the device has no room to keep it.
  int? _best;

  /// Adds the result of [run], if it has one, and that of other tabs. Returns
  /// `false` if the device has no room for it.
  bool _count(ArenaRun? run) {
    final results = [
      ?_store.loadBest(),
      ?_best,
      // Without a match there is no result.
      if (run != null && run.isOver && run.wins + run.losses > 0) run.wins,
    ];
    if (results.isEmpty) {
      return true;
    }
    return _store.saveBest(_best = results.reduce(max));
  }

  /// Shows what the device has, or else a new run. That one is only kept once
  /// the player has chosen a Leader.
  void _open() {
    if (engine.leaders.isEmpty) {
      _run = null;
      _emit(const ArenaUnavailable());
      return;
    }
    final kept = _kept = _store.load();
    final going = kept == null ? null : engine.repaired(kept);
    final run = _run = going ?? ArenaRun(seed: _newSeed());
    final isSaved = _count(going);
    _emit(
      ArenaUnderway(
        run,
        best: _best,
        replacesRun: kept != null && going == null,
        isSaved: isSaved,
      ),
    );
  }

  /// Whether another tab has changed what the device has. Then this one shows
  /// that, because the player decided on something that is not there any more.
  bool _hasMoved() {
    String text(ArenaRun? run) => jsonEncode(run?.toJson());
    if (text(_store.load()) == text(_kept)) {
      return false;
    }
    _open();
    return true;
  }

  /// A match can end after the player has left.
  void _emit(ArenaState state) {
    if (!isClosed) {
      emit(state);
    }
  }

  /// Changes the run by [step], which is one of the steps of [engine]. One that
  /// is not possible changes nothing.
  void act(ArenaRun Function(ArenaRun run) step) {
    if (!_hasMoved()) {
      _step(step);
    }
  }

  @override
  void take(ArenaStep step, {required ArenaView seen}) => act(
    (now) => now.seed == seen.run.seed
        ? engine.take(now, step, seen: seen.run.steps)
        : now,
  );

  /// What the pages show of [state].
  ArenaView viewOf(ArenaUnderway state) => _views[state] ??= ArenaView(
    id: '${state.run.seed}',
    run: state.run,
    leaders: engine.stageOf(state.run) == .leader
        ? engine.leaderOffers(state.run)
        : const [],
    offer: engine.offerIn(state.run),
    best: state.best,
    replacesRun: state.replacesRun,
  );

  // The screen asks at every frame.
  final Expando<ArenaView> _views = Expando();

  void _step(ArenaRun Function(ArenaRun run) step) {
    if (_run case final run?) {
      final next = step(run);
      if (!identical(next, run)) {
        final hasCounted = _count(next);
        final isSaved = _store.save(next) && hasCounted;
        _kept = _store.load();
        _run = next;
        _emit(ArenaUnderway(next, best: _best, isSaved: isSaved));
      }
    }
  }

  /// The match that the player is about to have, or `null` if there is none.
  ArenaMatch? get match => switch (state) {
    ArenaUnderway(:final run) => _matches[run] ??= engine.match(run),
    ArenaUnavailable() => null,
  };

  // The opponent has to draft a deck, and the screen asks at every frame.
  final Expando<ArenaMatch> _matches = Expando();

  /// Notes the end of the match [matchId], also if another tab was there in the
  /// meantime. Each match counts once.
  void matchEnded(String matchId, {required bool hasWon}) {
    _hasMoved();
    _step((run) => engine.finishMatch(run, matchId: matchId, hasWon: hasWon));
  }

  /// Forgets a run that is over, and begins the next one.
  @override
  void startAgain() {
    if (_hasMoved()) {
      return;
    }
    if (_run?.isOver ?? false) {
      _store.clear();
      _open();
    }
  }
}
