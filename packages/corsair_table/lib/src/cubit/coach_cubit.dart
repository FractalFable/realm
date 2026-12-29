import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';

import 'table_cubit.dart';
import 'table_state.dart';

/// What the coach has to say at the moment.
@immutable
sealed class CoachState {
  const CoachState();

  /// What it says about what [table] shows. The table can be a step ahead.
  CoachAdvice? adviceFor(TableActive table) => switch (this) {
    CoachSays(:final advice, :final sequence)
        when table.isInteractive && sequence == table.projectedState.sequence =>
      advice,
    _ => null,
  };
}

/// The player does without it.
final class const CoachOff() extends CoachState;

/// It is on, and the player has nothing to decide.
final class const CoachWaits() extends CoachState;

/// It looks for what the player could do.
final class const CoachThinks() extends CoachState;

/// It has [advice] for the decision after action [sequence] of the match.
final class const CoachSays(final CoachAdvice advice, final int sequence)
    extends CoachState;

/// It has no advice for this decision, because something went wrong.
final class const CoachFailed() extends CoachState;

/// A decision of a player: after which match so far, and what tells it from the
/// others.
typedef _Decision = ({
  ReplayRecord record,
  PlayerSeat seat,
  (String matchId, int seed, int sequence, PlayerSeat, ReplayActionEntry?) id,
});

/// Asks a [Coach] about each decision of the player at the table, while they
/// want that. It only says what they could do.
class CoachCubit extends Cubit<CoachState> {
  /// Creates a [CoachCubit] for the matches of [table]. Without a way to open a
  /// coach, there is none. The choice of the player stays in the storage.
  CoachCubit({required TableCubit table, this._open, this._storage})
    : _table = table,
      super(
        _open != null && _storage?.read(_name) == 'on'
            ? const CoachWaits()
            : const CoachOff(),
      ) {
    _changes = table.stream.listen(_look);
    _look(table.state);
  }

  static const _name = 'coach';

  final TableCubit _table;
  final OpenCoach? _open;
  final AppStorage? _storage;
  late final StreamSubscription<TableState> _changes;
  Coach? _coach;

  /// What the player has to decide now.
  _Decision? _decision;

  /// The question that has no answer yet. There is one at a time, because a
  /// player can be faster than the coach.
  Object? _question;

  bool get isOn => state is! CoachOff;

  /// Whether the player can have a coach at [table]: they play, and the match is
  /// on this device.
  bool canCoach(TableActive table) =>
      _open != null &&
      table.mode.isLocal &&
      table.projectedState.viewer.seat != null;

  /// Turns the coach on or off, also for the next matches.
  void toggle() {
    if (_open == null) return;
    final isOn = !this.isOn;
    _storage?.write(_name, isOn ? 'on' : 'off');
    _decision = null;
    if (isOn) {
      emit(const CoachWaits());
      _look(_table.state);
    } else {
      _stop();
      emit(const CoachOff());
    }
  }

  void _look(TableState table) {
    if (!isOn) return;
    final decision = _decisionAt(table);
    if (decision?.id == _decision?.id) return;
    _decision = decision;
    if (decision == null) {
      emit(const CoachWaits());
    } else {
      emit(const CoachThinks());
      unawaited(_ask());
    }
  }

  _Decision? _decisionAt(TableState table) {
    if (table is! TableActive || !canCoach(table) || !table.isInteractive) {
      return null;
    }
    final record = _table.localReplayRecord;
    final seat = table.projectedState.viewer.seat;
    if (record == null || seat == null) return null;
    return (
      record: record,
      seat: seat,
      // Going back to a checkpoint can lead to as many actions, but to others.
      id: (
        record.matchId,
        record.seed,
        table.projectedState.sequence,
        seat,
        record.actions.lastOrNull,
      ),
    );
  }

  Future<void> _ask() async {
    final decision = _decision;
    if (_question != null || decision == null) return;
    final question = _question = Object();
    CoachState answer;
    try {
      final coach = _coach ??= _open!(_table.catalog);
      final advice = await coach.advise(decision.record, decision.seat);
      answer = advice == null
          ? const CoachWaits()
          : CoachSays(advice, decision.id.$3);
      // Whatever it is, the match goes on without the coach.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, trace) {
      if (!isClosed) addError(error, trace);
      answer = const CoachFailed();
    }
    // Turned off meanwhile, and maybe on again.
    if (isClosed || !identical(question, _question)) return;
    _question = null;
    if (decision.id == _decision?.id) {
      emit(answer);
    } else {
      await _ask();
    }
  }

  void _stop() {
    _question = null;
    _coach?.close();
    _coach = null;
  }

  @override
  Future<void> close() async {
    _stop();
    await _changes.cancel();
    await super.close();
  }
}
