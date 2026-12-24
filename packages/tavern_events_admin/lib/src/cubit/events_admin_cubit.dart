import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/event_admin_repository.dart';

/// What is known about the events.
@immutable
sealed class EventsAdminState {
  const EventsAdminState();
}

/// The events are on their way.
final class EventsAdminLoading extends EventsAdminState {
  /// Creates a loading state.
  const EventsAdminLoading();
}

/// The events could not be fetched.
final class EventsAdminFailure extends EventsAdminState {
  /// Creates a failure caused by [error].
  const EventsAdminFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is EventsAdminFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The events as the server knows them.
final class EventsAdminReady extends EventsAdminState {
  /// Creates a ready state for [all].
  const EventsAdminReady(this.all);

  /// The events
  final EventsDto all;

  @override
  bool operator ==(Object other) =>
      other is EventsAdminReady && other.all == all;

  @override
  int get hashCode => all.hashCode;
}

/// Shows the events, and changes them on the server.
class EventsAdminCubit extends Cubit<EventsAdminState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  EventsAdminCubit(this._repository, {required this.onRefused})
    : super(const EventsAdminLoading());

  final EventAdminRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Fetches the events, and shows nothing until they are there.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const EventsAdminLoading());
    await refresh();
  }

  /// Fetches the events again and keeps showing the last answer meanwhile. If
  /// that fails, it stays, and this returns the error.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> refresh() {
    late final Future<ApiError?> thisFetch;
    Future<ApiError?> run() async {
      final result = await _repository.fetch();
      _reportRefusal(result);
      if (isClosed) {
        return null;
      }
      if (thisFetch != _latestFetch) {
        return await _latestFetch;
      }
      switch (result) {
        case Ok(:final value):
          emit(EventsAdminReady(value));
        case Err(:final error) when state is! EventsAdminReady:
          emit(EventsAdminFailure(error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Makes a change with [send], and then fetches the events.
  ///
  /// If that fetch fails, the last answer does not stay, because the change is
  /// not in it.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(EventAdminRepository repository) send,
  ) async {
    final result = await send(_repository);
    if (_reportRefusal(result) || isClosed) {
      return result;
    }
    // Also after an error: the events may be out of date, and that is why.
    final error = await refresh();
    if (error != null && result.isOk && !isClosed) {
      emit(EventsAdminFailure(error));
    }
    return result;
  }

  bool _reportRefusal(ApiResult<Object?> result) {
    final isRefused = isRefusal(result.errorOrNull);
    if (isRefused) {
      onRefused(); // Also after the person has left this section.
    }
    return isRefused;
  }
}

/// Whether [error] is about who asks. The app itself deals with those.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
