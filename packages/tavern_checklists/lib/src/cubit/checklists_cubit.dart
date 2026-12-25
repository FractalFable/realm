import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/checklist_repository.dart';
import 'checklist_day_cubit.dart';
import 'checklists_state.dart';
import 'current_round.dart';

/// Keeps the checklists up to date, by the server and by the clock, and changes
/// them.
class ChecklistsCubit extends Cubit<ChecklistsState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  ChecklistsCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 30),
    this.lookEvery = const Duration(seconds: 10),
    this._clock = DateTime.now,
  }) : super(const ChecklistsLoading());

  final ChecklistRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  /// How often it looks at the clock.
  final Duration lookEvery;

  final DateTime Function() _clock;
  final Map<TaskKey, bool> _sending = {};
  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Timer? _look;
  bool _fetchAgain = false;
  Future<ApiError?>? _fetching;

  /// Fetches the checklists, and follows changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _setLive(false);
    _look ??= Timer.periodic(lookEvery, (_) => _show());
    _signals ??= _repository.listen().listen((signal) {
      switch (signal) {
        case LiveConnected():
          _setLive(true);
          unawaited(refresh());
        case LiveLost():
          _setLive(false);
        case LiveReceived(:final event):
          if (event.type == checklistsChangedEvent) {
            unawaited(refresh());
          }
      }
    });
  }

  void _setLive(bool isLive) {
    if (isLive) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    }
  }

  /// To the minute, so that the state only changes when the screen does.
  DateTime _now() {
    final now = wallClock(_clock());
    return now.subtract(Duration(seconds: now.second));
  }

  /// Fetches the checklists. If that fails, the last ones stay, and this
  /// returns the error. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<ApiError?> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<ApiError?> _fetch() async {
    ApiError? error;
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      error = result.errorOrNull;
      _reportRefusal(result);
      if (!isClosed) {
        _take(result);
      }
    }
    return error;
  }

  /// Shows what arrived, or keeps what was there.
  void _take(ApiResult<ChecklistsDto> result) {
    switch ((result, state)) {
      case (Ok(:final value), _):
        _show(all: value, isOutdated: false);
      case (Err(), ChecklistsReady()):
        _show(isOutdated: true);
      case (Err(:final error), _):
        emit(ChecklistsFailure(error));
    }
  }

  /// Shows what is known, by the time that it is now.
  void _show({ChecklistsDto? all, bool? isOutdated}) {
    final before = switch (state) {
      final ChecklistsReady ready => ready,
      _ => null,
    };
    if (all ?? before?.all case final known? when !isClosed) {
      emit(
        ChecklistsReady(
          known,
          now: _now(),
          isOutdated: isOutdated ?? before?.isOutdated ?? false,
          sending: _sending,
        ),
      );
    }
  }

  /// Tries again after a failure.
  Future<void> retry() async {
    emit(const ChecklistsLoading());
    await refresh();
  }

  /// Ticks [task] off in [round], or takes that back. Returns why that failed,
  /// or `null`. Does nothing while an earlier tap on it is on its way.
  Future<ApiError?> tick(
    CurrentRound round,
    String task, {
    required bool isDone,
  }) async {
    final key = round.keyOf(task);
    if (_sending.containsKey(key)) {
      return null;
    }
    _sending[key] = isDone;
    _show();
    final result = await _repository.tick(
      TickTaskRequest(
        checklistId: round.checklist.id,
        day: round.round.day,
        startMinute: round.round.startMinute,
        task: task,
        isDone: isDone,
      ),
    );
    // Also after an error: the server may have stored it all the same.
    final isKnown =
        _reportRefusal(result) || isClosed || await refresh() == null;
    _sending.remove(key);
    _show(all: isKnown || !result.isOk ? null : _withTick(key, isDone));
    return result.errorOrNull;
  }

  /// Adds or changes a checklist, for an admin.
  Future<ApiResult<void>> save(SaveChecklistRequest request) =>
      _change(_repository.save(request));

  /// Removes a checklist, for an admin.
  Future<ApiResult<void>> delete(String id) => _change(_repository.delete(id));

  Future<ApiResult<void>> _change(Future<ApiResult<void>> change) async {
    final result = await change;
    if (!_reportRefusal(result) && !isClosed) {
      await refresh();
    }
    return result;
  }

  /// Looks up earlier days. Whoever calls this closes it.
  ChecklistDayCubit history() =>
      ChecklistDayCubit(_repository, onRefused: onRefused, clock: _clock);

  /// What is known, with a tick that the server took just before it was gone.
  ChecklistsDto? _withTick(TaskKey key, bool isDone) {
    if (state case ChecklistsReady(:final all)) {
      final (id, day, start, task) = key;
      TaskKey keyOf(ChecklistTickDto tick) =>
          (tick.checklistId, tick.day, tick.startMinute, tick.task);
      return ChecklistsDto(
        checklists: all.checklists,
        ticks: [
          ...all.ticks.where((tick) => keyOf(tick) != key),
          if (isDone)
            ChecklistTickDto(
              checklistId: id,
              day: day,
              startMinute: start,
              task: task,
              doneBy: null,
              doneAt: _clock(),
            ),
        ],
      );
    }
    return null;
  }

  /// Returns whether the server no longer accepts this person.
  bool _reportRefusal(ApiResult<Object?> result) {
    final isRefused = isRefusal(result.errorOrNull);
    if (isRefused) {
      onRefused(); // Also after the person has left.
    }
    return isRefused;
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    _look?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

/// Whether [error] is about who asks. The app itself deals with those.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
