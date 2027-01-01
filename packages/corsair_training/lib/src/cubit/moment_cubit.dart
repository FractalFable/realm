import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';

import '../findings/weak_spots.dart';
import '../repositories/findings_store.dart';
import '../repositories/played_matches.dart';

/// What is known about the new try of a player at a [Moment].
@immutable
sealed class MomentState {
  const MomentState();
}

/// The player has not moved yet.
final class MomentOpen extends MomentState {
  /// Creates a [MomentOpen].
  const MomentOpen();
}

/// The bot looks at the new move.
final class MomentJudging extends MomentState {
  /// Creates a [MomentJudging].
  const MomentJudging();
}

/// The bot has compared the new move with its own, and looked at the old one
/// again, so that both numbers come from the same bot.
final class MomentJudged extends MomentState {
  /// Creates a [MomentJudged].
  const MomentJudged({
    required this.before,
    required this.now,
    required this.isSame,
  });

  /// What the player did in the match.
  final ReviewedMove before;

  /// What they did now.
  final ReviewedMove now;

  /// Whether that is the same.
  final bool isSame;

  /// Whether the bot knows nothing clearly better any more. Giving up solves
  /// nothing, even if there was little left to win.
  bool get isSolved => now.better == null && now.kind != .giveUp;

  /// Whether it is better than in the match by more than chance.
  bool get isBetter => now.chance - before.chance >= 0.04;
}

/// The new move could not be judged because of a mistake in the app.
final class MomentUnjudged extends MomentState {
  /// Creates a [MomentUnjudged].
  const MomentUnjudged();
}

/// Judges the first move that a player makes at a [moment] of an old match.
class MomentCubit extends Cubit<MomentState> {
  /// Creates the cubit for a moment of [_match].
  MomentCubit({
    required this.moment,
    required this._match,
    required this._reviewer,
    required this._store,
  }) : super(const MomentOpen());

  final Moment moment;
  final ReplayRecord _match;
  final MoveReviewer _reviewer;
  final FindingsStore _store;

  /// Always the same, so nobody has to work it out again.
  Future<ReviewedMove>? _before;

  /// The move that is judged, or was.
  GameAction? _action;

  /// The player has come as far as [actions], which begin with those of the
  /// match before the moment.
  Future<void> played(List<ReplayActionEntry> actions) async {
    final step = moment.move.step;
    if (actions.length <= step) {
      _action = null;
      if (state is! MomentOpen) emit(const MomentOpen());
      return;
    }
    final action = actions[step].action;
    if (identical(action, _action)) return;
    _action = action;
    emit(const MomentJudging());
    try {
      final before = await _reviewBefore();
      final now = await _review(actions.take(step + 1));
      // The player can have begun again meanwhile.
      if (isClosed || !identical(action, _action)) return;
      final judged = MomentJudged(
        before: before,
        now: now,
        isSame: isSameAction(action, _match.actions[step].action),
      );
      if (judged.isSolved) _store.solve(moment);
      emit(judged);
      // Whatever goes wrong here, the player can play on.
    } on Object catch (error, trace) {
      if (isClosed || !identical(action, _action)) return;
      addError(error, trace);
      emit(const MomentUnjudged());
    }
  }

  Future<ReviewedMove> _reviewBefore() async {
    final asked = _before ??= _review(_match.actions);
    try {
      return await asked;
    } on Object {
      // The next try asks again, even if this one is over by now.
      if (identical(_before, asked)) _before = null;
      rethrow;
    }
  }

  Future<ReviewedMove> _review(Iterable<ReplayActionEntry> actions) async {
    final moves = await _reviewer.review(
      ReplayRecord(
        matchId: _match.matchId,
        packVersion: _match.packVersion,
        seed: _match.seed,
        p1Deck: _match.p1Deck,
        p2Deck: _match.p2Deck,
        actions: actions.toList(),
        terms: _match.terms,
      ),
      .p1,
      steps: [moment.move.step],
    );
    return moves.single;
  }

  @override
  Future<void> close() {
    _reviewer.close();
    return super.close();
  }
}
