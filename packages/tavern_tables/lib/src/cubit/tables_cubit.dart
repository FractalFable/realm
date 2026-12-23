import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/table_repository.dart';

/// What is known about the tables.
@immutable
sealed class TablesState {
  const TablesState();
}

/// The tables are on their way.
final class TablesLoading extends TablesState {
  /// Creates a loading state.
  const TablesLoading();
}

/// The tables could not be fetched.
final class TablesFailure extends TablesState {
  /// Creates a failure caused by [error].
  const TablesFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is TablesFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The tables as the server knows them.
final class TablesReady extends TablesState {
  /// Creates a ready state for [list].
  const TablesReady(this.list);

  /// Every table, in the order to show them.
  final TableListDto list;

  @override
  bool operator ==(Object other) => other is TablesReady && other.list == list;

  @override
  int get hashCode => list.hashCode;
}

/// Shows the tables to an admin, and changes them on the server.
///
/// Every change fetches the tables again, because others may work on them too.
class TablesCubit extends Cubit<TablesState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  TablesCubit(this._repository, {required this.onRefused})
    : super(const TablesLoading());

  final TableRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// How many changes that end a code have no answer yet.
  int _endingCodes = 0;

  /// Fetches the tables.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const TablesLoading());
    await refresh();
  }

  /// Fetches the tables again and keeps showing the last ones meanwhile. If
  /// that fails, they stay, and this returns the error.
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
        case Ok() when _endingCodes > 0:
          break; // It may still have the old code. The change fetches again.
        case Ok(:final value):
          emit(TablesReady(value));
        case Err(:final error) when state is! TablesReady:
          emit(TablesFailure(error));
        case Err():
          break; // Better the last tables than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Makes a change with [send], and then fetches the tables.
  ///
  /// Nobody may print a card whose code no longer works. So if that fetch fails
  /// the last tables do not stay, and with [endsCode] they go away at once.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(TableRepository repository) send, {
    bool endsCode = false,
  }) async {
    if (endsCode) {
      _endingCodes++;
    }
    if (endsCode && !isClosed) {
      _latestFetch = null; // An answer from before the change has the old code.
      emit(const TablesLoading());
    }
    final ApiResult<void> result;
    try {
      result = await send(_repository);
    } finally {
      if (endsCode) {
        _endingCodes--;
      }
    }
    final isRefused = _reportRefusal(result);
    if (isClosed) {
      return result;
    }
    // Also after an error: the list may be out of date, and that is why.
    final error = isRefused ? null : await refresh();
    if (!isClosed) {
      if (error != null) {
        emit(TablesFailure(error));
      } else if (result.errorOrNull case final refusal?
          when isRefused && state is TablesLoading) {
        emit(TablesFailure(refusal));
      }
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
