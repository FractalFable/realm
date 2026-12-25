import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../repositories/checklist_repository.dart';
import 'checklists_cubit.dart';
import 'past_round.dart';

/// What is known about the checklists of one [day].
@immutable
sealed class ChecklistDayState {
  const ChecklistDayState(this.day);

  /// The date, as midnight UTC.
  final DateTime day;
}

/// The day is on its way.
final class ChecklistDayLoading extends ChecklistDayState {
  /// Creates a loading state.
  const ChecklistDayLoading(super.day);
}

/// The day could not be fetched.
final class ChecklistDayFailure extends ChecklistDayState {
  /// Creates a failure caused by [error].
  const ChecklistDayFailure(super.day, this.error);

  /// Why it failed.
  final ApiError error;
}

/// The day as the server knows it.
final class ChecklistDayReady extends ChecklistDayState {
  /// Creates a ready state.
  const ChecklistDayReady(super.day, this.rounds);

  /// What became of each round.
  final List<PastRound> rounds;
}

/// Looks up who has done what, one day at a time.
class ChecklistDayCubit extends Cubit<ChecklistDayState> {
  /// Creates a cubit for the day before; call [show].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  ChecklistDayCubit(
    this._repository, {
    required this.onRefused,
    this._clock = DateTime.now,
  }) : super(ChecklistDayLoading(_today(_clock).subtract(_oneDay)));

  static const _oneDay = Duration(days: 1);

  static DateTime _today(DateTime Function() clock) {
    final now = clock();
    return DateTime.utc(now.year, now.month, now.day);
  }

  final ChecklistRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  final DateTime Function() _clock;

  /// Whether there is a day after this one to look at.
  bool get hasNext => state.day.isBefore(_today(_clock));

  /// Whether the server still knows the day before this one.
  bool get hasPrevious =>
      state.day.isAfter(_today(_clock).subtract(checklistHistory));

  /// Shows the day that is this many [days] after the one on the screen.
  Future<void> move(int days) => show(state.day.add(_oneDay * days));

  /// Fetches [day], or the one on the screen.
  Future<void> show([DateTime? day]) async {
    final loading = ChecklistDayLoading(day ?? state.day);
    emit(loading);
    final result = await _repository.fetchDay(loading.day);
    if (isRefusal(result.errorOrNull)) {
      onRefused(); // Also after the person has left.
    }
    // Somebody may have gone on to another day meanwhile.
    if (isClosed || !identical(state, loading)) {
      return;
    }
    emit(switch (result) {
      Ok(:final value) => ChecklistDayReady(
        loading.day,
        PastRound.on(loading.day, value, now: wallClock(_clock())),
      ),
      Err(:final error) => ChecklistDayFailure(loading.day, error),
    });
  }
}
