import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../repositories/guest_order_repository.dart';

/// What the guest's table has called the staff for.
@immutable
class TableCalls {
  /// Creates a state. Without anything, nobody has called.
  TableCalls({
    Set<TableCallKind> open = const {},
    Set<TableCallKind> sending = const {},
    this.failed,
  }) : open = Set.unmodifiable(open),
       sending = Set.unmodifiable(sending);

  /// The staff know about these, and are on their way.
  final Set<TableCallKind> open;

  /// These have no answer from the server yet.
  final Set<TableCallKind> sending;

  /// The last call that failed and why, until the guest calls again or the
  /// server turns out to have it.
  final ({TableCallKind kind, ApiError error})? failed;

  @override
  bool operator ==(Object other) =>
      other is TableCalls &&
      setEquals(other.open, open) &&
      setEquals(other.sending, sending) &&
      other.failed == failed;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(open),
    Object.hashAllUnordered(sending),
    failed,
  );
}

/// Calls the staff to the guest's table. It asks the server again every
/// [interval] while a call is open, to see when it is done, and after it could
/// not reach the server.
class TableCallsCubit extends Cubit<TableCalls> {
  /// Creates a cubit without a table; call [watch].
  TableCallsCubit(
    this._repository, {
    this.interval = const Duration(seconds: 15),
  }) : super(TableCalls());

  final GuestOrderRepository _repository;

  /// How long to wait between two questions.
  final Duration interval;

  TableCode? _code;
  Timer? _next;
  int _latestFetch = 0;

  /// Starts with the table with this [code], which somebody else there may have
  /// called from already.
  Future<void> watch(TableCode code) {
    _code = code;
    return refresh();
  }

  /// Calls the staff. Does nothing without a table, or if they know already.
  Future<void> call(TableCallKind kind) async {
    final code = _code;
    if (code == null ||
        state.open.contains(kind) ||
        state.sending.contains(kind)) {
      return;
    }
    emit(TableCalls(open: state.open, sending: {...state.sending, kind}));
    final result = await _repository.callStaff(code, kind);
    if (isClosed) {
      return;
    }
    final error = result.errorOrNull;
    emit(
      TableCalls(
        open: {...state.open, if (error == null) kind},
        sending: state.sending.difference({kind}),
        failed: error == null ? state.failed : (kind: kind, error: error),
      ),
    );
    switch (error?.code) {
      case null:
        _latestFetch++; // An answer from before does not have it.
        _schedule();
      case .rateLimited || .notFound:
        break; // The server has refused it.
      case _:
        // The call may have arrived, and only its answer got lost.
        await refresh();
    }
  }

  /// Asks the server which calls are still open. If it cannot be reached, the
  /// last ones stay, and it tries again later.
  Future<void> refresh() async {
    _next?.cancel();
    final code = _code;
    if (code == null || isClosed) {
      return;
    }
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetchCalls(code);
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    final open = switch (result) {
      Ok(:final value) => value.kinds,
      // The table has a new code, so this one never gets an answer again.
      Err(:final error) when error.code == .notFound => const <TableCallKind>{},
      Err() => state.open,
    };
    final failed = state.failed;
    emit(
      TableCalls(
        open: open,
        sending: state.sending,
        failed: open.contains(failed?.kind) ? null : failed,
      ),
    );
    final isGone = result.errorOrNull?.code == .notFound;
    if (open.isNotEmpty || (result is Err && !isGone)) {
      _schedule();
    }
  }

  void _schedule() {
    _next?.cancel();
    _next = Timer(interval, () => unawaited(refresh()));
  }

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }
}
