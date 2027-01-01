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
  /// `null` as long as the player shall think first.
  CoachAdvice? adviceFor(TableActive table) => switch (this) {
    CoachSays(:final advice, :final sequence, isHeldBack: false)
        when table.canThink && sequence == table.projectedState.sequence =>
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
final class const CoachSays(
  final CoachAdvice advice,
  final int sequence, {

  /// Whether the player has not asked for it yet, see [LessonHelp.letsThink].
  final bool isHeldBack = false,
}) extends CoachState;

/// It has no advice for this decision, because something went wrong.
final class const CoachFailed() extends CoachState;

/// What a teacher thinks of the last move of the player.
enum TeacherVerdict {
  /// It would have done the same.
  same,

  /// It would have done something else, but that is no worse.
  fine,

  /// It would clearly have done something else.
  other,
}

/// A decision of a player: after which match so far, and what tells it from the
/// others.
typedef _Decision = ({
  /// `null` online, where only the server has all of it.
  ReplayRecord? record,
  PlayerSeat seat,
  (String matchId, int seed, int sequence, PlayerSeat, ReplayActionEntry?) id,
});

/// Asks a [Coach] about each decision of the player at the table, while they
/// want that. It only says what they could do.
///
/// In an online match, the server asks its own coach, and the others at the table
/// see it. So a player turns it on for online matches separately.
///
/// In a lesson, the coach is a teacher: it is there from the start, and a player
/// turns it off for lessons only.
class CoachCubit extends Cubit<CoachState> {
  /// Creates a [CoachCubit] for the matches of [table]. Without a way to open a
  /// coach, there is none on this device. The choice of the player stays in the
  /// storage.
  CoachCubit({
    required TableCubit table,
    this._open,
    this._storage,
    this.lesson,
  }) : _table = table,
       super(const CoachOff()) {
    _changes = table.stream.listen(_look);
    _isOnline = _isAtOnline(table.state);
    if (_isWanted) emit(const CoachWaits());
    _look(table.state);
  }

  /// How it teaches, or `null` for a match that is no lesson.
  final LessonHelp? lesson;

  /// What it thinks of the last move, and what it would have done. `null` if it
  /// has nothing to say about that.
  ({TeacherVerdict verdict, CoachIdea idea})? get remark => _remark;
  ({TeacherVerdict verdict, CoachIdea idea})? _remark;

  /// Whether the player wants to see the idea for this decision.
  bool get wantsIdea => _wantsIdea;
  bool _wantsIdea = false;

  bool get _holdsBack => lesson == .letsThink && !_wantsIdea;

  /// The match at the table is an online one.
  late bool _isOnline;

  /// What the player chose, for online matches and others.
  final Map<bool, bool> _wanted = {};

  String _nameOf({required bool isOnline}) => isOnline
      ? 'coach_online'
      : lesson != null
      ? 'teacher'
      : 'coach';

  bool get _isWanted =>
      (_isOnline || _open != null) &&
      (_wanted[_isOnline] ??= switch (_storage?.read(
        _nameOf(isOnline: _isOnline),
      )) {
        null => lesson != null && !_isOnline,
        final kept => kept == 'on',
      });

  static bool _isAtOnline(TableState table) => switch (table) {
    TableActive(:final mode) => mode == .online,
    TableConnecting() => true,
    _ => false,
  };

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

  /// Whether the player can have a coach at [table]: they play, and there is one
  /// on this device, or the server lets them ask its own.
  bool canCoach(TableActive table) =>
      table.projectedState.viewer.seat != null &&
      (table.mode == .online
          ? table.allowsCoach
          : _open != null && table.mode.isLocal);

  /// Turns the coach on or off, also for the next matches.
  void toggle() {
    if (!_isOnline && _open == null) return;
    final isOn = _wanted[_isOnline] = !this.isOn;
    _storage?.write(_nameOf(isOnline: _isOnline), isOn ? 'on' : 'off');
    _decision = null;
    _remark = null;
    if (isOn) {
      emit(const CoachWaits());
      _look(_table.state);
    } else {
      _stop();
      emit(const CoachOff());
    }
  }

  /// Shows the idea for this decision, as soon as there is one.
  void showIdea() {
    _wantsIdea = true;
    emit(switch (state) {
      CoachSays(:final advice, :final sequence) => CoachSays(advice, sequence),
      // Another one, so that the table hears of it.
      // ignore: prefer_const_constructors
      CoachThinks() => CoachThinks(),
      final state => state,
    });
  }

  /// What a teacher says to the move with which the player has answered
  /// [decision]. Who has seen its idea needs no praise for doing it.
  ({TeacherVerdict verdict, CoachIdea idea})? _remarkOn(_Decision? decision) {
    final before = decision?.record;
    final after = _table.localReplayRecord;
    if (state case CoachSays(:final advice, isHeldBack: true)
        when before != null &&
            after != null &&
            after.matchId == before.matchId &&
            after.seed == before.seed &&
            after.actions.length > before.actions.length) {
      final move = after.actions[before.actions.length].action;
      final verdict = _isLike(move, advice.best.action)
          ? TeacherVerdict.same
          : advice.isClear
          ? TeacherVerdict.other
          : advice.ideas.any((idea) => _isLike(move, idea.action))
          ? TeacherVerdict.fine
          : null;
      return verdict == null ? null : (verdict: verdict, idea: advice.best);
    }
    return null;
  }

  /// Whether both do the same, wherever a card goes, however much Energy it gets
  /// at once, and whichever card of a search comes first.
  static bool _isLike(GameAction a, GameAction b) => switch ((a, b)) {
    (final AttachEnergyAction a, final AttachEnergyAction b) =>
      a.targetInstanceId == b.targetInstanceId,
    (final PlayCardAction a, final PlayCardAction b) =>
      a.handInstanceId == b.handInstanceId,
    (
      SelectRevealedCardsAction(chosenInstanceIds: final a),
      SelectRevealedCardsAction(chosenInstanceIds: final b),
    ) =>
      a.length == b.length && a.every(b.contains),
    _ => isSameAction(a, b),
  };

  void _look(TableState table) {
    if (_isAtOnline(table) != _isOnline) {
      _isOnline = !_isOnline;
      _decision = null;
      _stop();
      emit(_isWanted ? const CoachWaits() : const CoachOff());
    }
    if (!isOn) return;
    final decision = _decisionAt(table);
    if (decision?.id == _decision?.id) return;
    // It stays while the opponent moves, until the player has moved again.
    if (_decision != null) _remark = _remarkOn(_decision);
    _wantsIdea = false;
    _decision = decision;
    if (decision == null) {
      emit(const CoachWaits());
    } else {
      emit(const CoachThinks());
      unawaited(_ask());
    }
  }

  _Decision? _decisionAt(TableState table) {
    if (table is! TableActive || !canCoach(table) || !table.canThink) {
      return null;
    }
    final record = _table.localReplayRecord;
    final seat = table.projectedState.viewer.seat;
    if (seat == null) return null;
    if (_isOnline) {
      // It is asked again after the connection was lost.
      return !_table.isOnline ||
              table.reconnecting ||
              _seatToMove(table.projectedState) != seat
          ? null
          : (
              record: null,
              seat: seat,
              id: (
                table.projectedState.matchId,
                0,
                table.projectedState.sequence,
                seat,
                null,
              ),
            );
    }
    if (record == null) return null;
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

  /// Whose choice the match waits for.
  static PlayerSeat _seatToMove(ProjectedGameState state) =>
      state.pendingPrompt?.player ??
      state.battle?.defenderSeat ??
      state.activePlayer;

  Future<void> _ask() async {
    final decision = _decision;
    if (_question != null || decision == null) return;
    final question = _question = Object();
    CoachState answer;
    try {
      final advice = await switch (decision.record) {
        final record? => (_coach ??= _open!(
          _table.catalog,
        )).advise(record, decision.seat),
        null => _table.askOnlineCoach(decision.id.$3),
      };
      answer = advice == null
          ? const CoachWaits()
          : CoachSays(advice, decision.id.$3, isHeldBack: _holdsBack);
      // Whatever it is, the match goes on without the coach.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, trace) {
      // An answer that comes too late says nothing.
      if (!isClosed &&
          identical(question, _question) &&
          decision.id == _decision?.id) {
        addError(error, trace);
      }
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
