import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/voyage_store.dart';
import 'voyage_state.dart';

/// Leads the player through a voyage and keeps it after every step.
class VoyageCubit extends Cubit<VoyageState> {
  /// Creates a [VoyageCubit] that goes on with the voyage in `store`.
  /// [newSeed] decides everything that a voyage leaves to chance.
  VoyageCubit({
    required this.engine,
    required this._store,
    int Function()? newSeed,
  }) : _newSeed = newSeed ?? _randomSeed,
       super(const VoyageUnavailable()) {
    _open();
  }

  static int _randomSeed() => Random().nextInt(0x7FFFFFFF);

  /// The rules, for the current cards.
  final VoyageEngine engine;

  final VoyageStore _store;
  final int Function() _newSeed;

  VoyageState _choosing({required bool replacesRun, required bool isSaved}) {
    if (engine.leaders.isEmpty) {
      return const VoyageUnavailable();
    }
    final seed = _newSeed();
    return VoyageChoosing(
      seed: seed,
      leaders: engine.startLeaders(seed),
      beaten: engine.customLeaders(_progress.leaders),
      others: _progress.won > 0 ? engine.leaders : const [],
      level: _progress.level,
      openLevel: _progress.level,
      isSurvival: _wasSurvival,
      survived: _progress.survived,
      replacesRun: replacesRun,
      isSaved: isSaved,
    );
  }

  /// What the device had when this tab last looked, to notice when another one
  /// goes on with the voyage or starts a new one.
  VoyageRun? _kept;

  /// The voyage that goes on. Unlike [state] it changes after [close], too.
  VoyageRun? _run;

  /// Whether the last voyage of this visit was a survival run. Then the next one
  /// is, too, unless the player chooses something else.
  bool _wasSurvival = false;

  /// The most fights that the player has won in a survival run on [level].
  int survivedOn(int level) => _progress.survived[level] ?? 0;

  /// What the player has reached, also if the device has no room to keep it.
  VoyageProgress _progress = VoyageProgress();

  /// Adds what [run] and other tabs have reached. Returns `false` if the device
  /// has no room for it.
  bool _advance(VoyageRun? run) {
    final kept = _store.loadProgress();
    final now = kept.joined(_progress);
    _progress = run == null ? now : engine.progressWith(now, run);
    return kept.covers(_progress) || _store.saveProgress(_progress);
  }

  /// Shows what the device has.
  void _open() {
    final kept = _kept = _store.load();
    final run = _run = kept == null ? null : engine.repaired(kept);
    final isSaved = _advance(run);
    _emit(
      run == null
          ? _choosing(replacesRun: kept != null, isSaved: isSaved)
          : VoyageUnderway(run, isSaved: isSaved),
    );
  }

  /// Whether another tab has changed what the device has. Then this one shows
  /// that, because the player decided on something that is not there any more.
  bool _hasMoved() {
    String text(VoyageRun? run) => jsonEncode(run?.toJson());
    if (text(_store.load()) == text(_kept)) {
      return false;
    }
    _open();
    return true;
  }

  void _show(VoyageRun run) {
    final hasAdvanced = _advance(run);
    final isSaved = _store.save(run) && hasAdvanced;
    _kept = _store.load();
    _run = run;
    _emit(VoyageUnderway(run, isSaved: isSaved));
  }

  /// A fight can end after the player has left.
  void _emit(VoyageState state) {
    if (!isClosed) {
      emit(state);
    }
  }

  /// Sets out with [leaderId], one of the offered Leaders.
  void start(String leaderId) {
    if (_hasMoved()) {
      return;
    }
    if (state case final VoyageChoosing choosing
        when choosing.offers(leaderId)) {
      _show(
        engine.start(
          seed: choosing.seed,
          leaderId: leaderId,
          level: choosing.level,
          isSurvival: choosing.isSurvival,
        ),
      );
    }
  }

  /// Makes the next voyage as hard as [level], if that is open.
  void chooseLevel(int level) {
    if (state case final VoyageChoosing choosing
        when level >= 1 && level <= choosing.openLevel) {
      _emit(choosing.on(level: level));
    }
  }

  /// Makes the next voyage a survival run, or one over three seas.
  void chooseSurvival({required bool isSurvival}) {
    if (state case final VoyageChoosing choosing) {
      _emit(choosing.on(isSurvival: isSurvival));
    }
  }

  /// Changes the voyage by [step], which is one of the steps of [engine]. One
  /// that is not possible changes nothing.
  void act(VoyageRun Function(VoyageRun run) step) {
    if (!_hasMoved()) {
      _step(step);
    }
  }

  void _step(VoyageRun Function(VoyageRun run) step) {
    if (_run case final run?) {
      final next = step(run);
      if (!identical(next, run)) {
        _show(next);
      }
    }
  }

  /// The fight that the player is about to have, or `null` if there is none.
  VoyageFight? get fight => switch (state) {
    VoyageUnderway(:final run) => _fights[run] ??= engine.fight(run),
    VoyageChoosing() || VoyageUnavailable() => null,
  };

  // Working out a fight builds a deck, and the screen asks at every frame.
  final Expando<VoyageFight> _fights = Expando();

  /// Notes the end of the fight [fightId], also if another tab was there in the
  /// meantime. Each fight counts once.
  void fightEnded(String fightId, {required bool hasWon, int lifeLeft = 0}) {
    _hasMoved();
    _step(
      (run) => engine.finishFight(
        run,
        fightId: fightId,
        hasWon: hasWon,
        lifeLeft: lifeLeft,
      ),
    );
  }

  /// Forgets a voyage that is over, and offers the next one.
  void startAgain() {
    if (_hasMoved()) {
      return;
    }
    if (state case VoyageUnderway(
      run: VoyageRun(stop: VoyageOver(), :final isSurvival),
    )) {
      _wasSurvival = isSurvival;
      _store.clear();
      _open();
    }
  }
}
