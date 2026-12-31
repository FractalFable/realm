import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';

import 'coach_cubit.dart';
import 'table_cubit.dart';
import 'table_state.dart';

/// A situation that a teacher explains when it comes for the first time.
///
/// The device keeps the names, so they must not change.
enum TeacherMoment {
  /// Who begins.
  turnOrder,

  /// Keep the first hand or not.
  firstHand,

  /// The first turn: what cards cost.
  ownTurn,

  /// One more hit wins.
  lastHit,

  /// The first attack on the Leader.
  attack,

  /// Energy for a fighter.
  giveEnergy,

  /// A Character of the opponent can be attacked.
  attackCharacter,

  /// The next hit loses.
  lastLife,

  /// There is nothing more to do.
  endTurn,

  /// An attack that a Blocker can take.
  block,

  /// An attack that cards of the hand can stop.
  counter,

  /// A lost Life card with a Trigger.
  lifeTrigger,

  /// An effect asks for a choice.
  cardAsks,
}

/// What there is to explain about the decision of the player at [table], the
/// most important first. Empty if they have nothing to decide.
List<TeacherMoment> teacherMomentsOf(TableActive table, CardCatalog catalog) {
  final seat = table.projectedState.viewer.seat;
  if (!table.isInteractive || seat == null) return const [];
  switch (table.projectedState.pendingPrompt) {
    case VisiblePrompt(:final prompt) when prompt.player == seat:
      return [
        switch (prompt) {
          ChooseTurnOrderPrompt() => .turnOrder,
          MulliganPrompt() => .firstHand,
          LifeTriggerPrompt() => .lifeTrigger,
          _ => .cardAsks,
        },
      ];
    case _?:
      return const [];
    case null:
  }
  final hints = table.legalHints;
  if (hints == null) return const [];
  if (table.projectedState.battle case final battle?) {
    return [
      if (battle.defenderSeat == seat)
        if (battle.step == .block)
          .block
        else if (battle.step == .counter)
          .counter,
    ];
  }
  if (!table.isViewerMainPhase) return const [];
  final own = table.bottomBoard;
  final leader = table.topBoard.leader.instanceId;
  final targets = {
    for (final targets in hints.attackTargetsByAttacker.values) ...targets,
  };
  final canGive = own.activeEnergy > 0 && hints.energyTargetIds.isNotEmpty;
  return [
    .ownTurn,
    if (targets.contains(leader)) ...[
      if (table.topBoard.life.isEmpty) .lastHit,
      .attack,
    ],
    if (targets.isNotEmpty && canGive) .giveEnergy,
    if (targets.any((id) => id != leader)) .attackCharacter,
    if (own.life.isEmpty) .lastLife,
    if (targets.isEmpty && hints.playableHandIds.isEmpty) .endTurn,
  ];
}

/// Says what to explain at the table of a lesson: each [TeacherMoment] once, and
/// one for each decision at most. `null` while there is nothing.
class TeacherCubit extends Cubit<TeacherMoment?> {
  /// Creates a [TeacherCubit] for the lesson at [table]. It says nothing without
  /// a lesson, or while the [coach] is off.
  TeacherCubit({
    required TableCubit table,
    required CoachCubit coach,
    this._storage,
    this._lesson,
  }) : _table = table,
       _coach = coach,
       super(null) {
    if (_lesson == null) return;
    _changes = [
      table.stream.listen((_) => _look()),
      coach.stream.listen((_) => _look()),
    ];
    _look();
  }

  static const _name = 'teacher_told';

  final TableCubit _table;
  final CoachCubit _coach;
  final AppStorage? _storage;
  final LessonHelp? _lesson;
  List<StreamSubscription<Object?>> _changes = const [];

  /// The match that [_told] is about.
  String? _match;
  Set<TeacherMoment> _told = {};

  /// The decision for which something was explained.
  int? _sequence;

  void _look() {
    final table = _table.state;
    if (table is! TableActive || !_coach.isOn) {
      // What was not read comes again.
      if (state != null) _sequence = null;
      emit(null);
      return;
    }
    _open(table.projectedState.matchId);
    final sequence = table.projectedState.sequence;
    final moments = teacherMomentsOf(table, _table.catalog);
    if (state case final shown?) {
      if (sequence == _sequence && moments.contains(shown)) return;
      // The player has gone on without closing it.
      _keep(shown);
    }
    final next = sequence == _sequence
        ? null
        : moments.where((moment) => !_told.contains(moment)).firstOrNull;
    if (next != null) _sequence = sequence;
    emit(next);
  }

  /// Finds out what the player has already heard. The first lesson begins at the
  /// beginning each time, but not again when the page is loaded again.
  void _open(String match) {
    if (match == _match) return;
    _match = match;
    _sequence = null;
    final [kept, ...names] = (_storage?.read(_name) ?? '').split('\n');
    _told = {
      if (_lesson != .fromTheStart || kept == match)
        for (final moment in TeacherMoment.values)
          if (names.contains(moment.name)) moment,
    };
  }

  /// The player has read it.
  void dismiss() {
    if (state case final shown?) {
      _keep(shown);
      emit(null);
    }
  }

  void _keep(TeacherMoment moment) {
    _told.add(moment);
    _storage?.write(
      _name,
      [?_match, for (final moment in _told) moment.name].join('\n'),
    );
  }

  @override
  Future<void> close() async {
    for (final change in _changes) {
      await change.cancel();
    }
    await super.close();
  }
}
