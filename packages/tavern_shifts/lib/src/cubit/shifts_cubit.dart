import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/shift_repository.dart';

/// What is known about the week from [monday].
@immutable
sealed class ShiftsState {
  const ShiftsState(this.monday);

  /// The first day of the week, as midnight UTC.
  final DateTime monday;
}

/// The week is on its way.
final class ShiftsLoading extends ShiftsState {
  /// Creates a loading state for the week from [monday].
  const ShiftsLoading(super.monday);

  @override
  bool operator ==(Object other) =>
      other is ShiftsLoading && other.monday == monday;

  @override
  int get hashCode => monday.hashCode;
}

/// The week could not be fetched.
final class ShiftsFailure extends ShiftsState {
  /// Creates a failure of the week from [monday], caused by [error].
  const ShiftsFailure(super.monday, this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is ShiftsFailure && other.monday == monday && other.error == error;

  @override
  int get hashCode => Object.hash(monday, error);
}

/// The week as the server knows it.
final class ShiftsReady extends ShiftsState {
  /// Creates a ready state for [schedule].
  ShiftsReady(this.schedule) : super(schedule.firstDay);

  /// Who works when.
  final ScheduleDto schedule;

  @override
  bool operator ==(Object other) =>
      other is ShiftsReady && other.schedule == schedule;

  @override
  int get hashCode => schedule.hashCode;
}

/// Shows one week of shifts, and changes them on the server.
class ShiftsCubit extends Cubit<ShiftsState> {
  /// Creates a cubit for the week that [today] is in; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  ShiftsCubit(
    this._repository, {
    required DateTime today,
    required this.onRefused,
  }) : super(ShiftsLoading(mondayOf(today)));

  final ShiftRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Fetches the week again, and shows nothing until it is there.
  Future<void> load() => show(state.monday);

  /// Shows the week that [day] is in.
  Future<void> show(DateTime day) async {
    if (isClosed) {
      return;
    }
    emit(ShiftsLoading(mondayOf(day)));
    await refresh();
  }

  /// Fetches the week again and keeps showing the last answer meanwhile. If
  /// that fails, it stays, and this returns the error.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> refresh() {
    late final Future<ApiError?> thisFetch;
    Future<ApiError?> run() async {
      final result = await _repository.fetch(state.monday);
      _reportRefusal(result);
      if (isClosed) {
        return null;
      }
      if (thisFetch != _latestFetch) {
        return await _latestFetch;
      }
      switch (result) {
        case Ok(:final value):
          emit(ShiftsReady(value));
        case Err(:final error) when state is! ShiftsReady:
          emit(ShiftsFailure(state.monday, error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Makes a change with [send], and then fetches the week.
  ///
  /// If that fetch fails, the last answer does not stay, because the change is
  /// not in it.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(ShiftRepository repository) send,
  ) async {
    final result = await send(_repository);
    if (_reportRefusal(result) || isClosed) {
      return result;
    }
    // Also after an error: the week may be out of date, and that is why.
    final error = await refresh();
    if (error != null && !isClosed) {
      emit(ShiftsFailure(state.monday, error));
    }
    return result;
  }

  bool _reportRefusal(ApiResult<Object?> result) {
    final isRefused = switch (result.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    if (isRefused) {
      onRefused(); // Also after the person has left this section.
    }
    return isRefused;
  }
}
