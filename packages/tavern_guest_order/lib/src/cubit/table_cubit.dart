import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/guest_order_repository.dart';

/// What is known about the table where the guest sits.
@immutable
sealed class TableState {
  const TableState();
}

/// The table is on its way.
final class TableLoading extends TableState {
  /// Creates a loading state.
  const TableLoading();
}

/// The guest sits at [table] and can order.
final class TableFound extends TableState {
  /// Creates a state for [table].
  const TableFound(this.table);

  /// The table of the scanned code.
  final GuestTableDto table;

  @override
  bool operator ==(Object other) => other is TableFound && other.table == table;

  @override
  int get hashCode => table.hashCode;
}

/// The guest has no table, and collects what they order.
final class TableTakeaway extends TableState {
  /// Creates the state.
  const TableTakeaway(this.takeaway);

  /// Whether the venue takes such orders now.
  final TakeawayDto takeaway;

  @override
  bool operator ==(Object other) =>
      other is TableTakeaway && other.takeaway == takeaway;

  @override
  int get hashCode => takeaway.hashCode;
}

/// The code belongs to no table, so the card is out of date.
final class TableUnknown extends TableState {
  /// Creates the state.
  const TableUnknown();
}

/// The server gave no answer. Trying again may help.
final class TableFailure extends TableState {
  /// Creates the state.
  const TableFailure();
}

/// Finds the table that a guest scanned. Without one, it asks every [interval]
/// whether the guest can order.
class TableCubit extends Cubit<TableState> {
  /// Creates a cubit for the scanned [code], which can be damaged; call [load].
  TableCubit(this._repository, {required String code})
    : _code = _parse(code),
      _isTakeaway = false,
      interval = Duration.zero,
      super(const TableLoading());

  /// Creates a cubit for a guest without a table, who orders to take away;
  /// call [load].
  TableCubit.takeaway(
    this._repository, {
    this.interval = const Duration(seconds: 30),
  }) : _code = null,
       _isTakeaway = true,
       super(const TableLoading());

  final GuestOrderRepository _repository;
  final TableCode? _code;
  final bool _isTakeaway;

  /// How long to wait between two questions about takeaway.
  final Duration interval;
  Timer? _next;
  int _latest = 0;

  /// The code for orders, or `null` if there is no such table.
  TableCode? get code => state is TableFound ? _code : null;

  /// Whether the guest can order now.
  bool get canOrder => switch (state) {
    TableFound() => true,
    TableTakeaway(:final takeaway) => takeaway.canOrder,
    TableLoading() || TableUnknown() || TableFailure() => false,
  };

  /// Asks the server for the table, or whether it takes orders without one.
  Future<void> load() async {
    if (_isTakeaway) {
      return await _loadTakeaway();
    }
    final code = _code;
    if (code == null) {
      return emit(const TableUnknown());
    }
    emit(const TableLoading());
    final result = await _repository.findTable(code);
    if (isClosed) {
      return;
    }
    emit(switch (result) {
      Ok(:final value) => TableFound(value),
      Err(:final error) when error.code == .notFound => const TableUnknown(),
      Err() => const TableFailure(),
    });
  }

  Future<void> _loadTakeaway() async {
    _next?.cancel();
    final request = ++_latest;
    final result = await _repository.fetchTakeaway();
    if (isClosed || request != _latest) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(TableTakeaway(value));
      case Err() when state is! TableTakeaway:
        emit(const TableFailure());
      case Err():
        break; // The last answer stays, and the server decides anyway.
    }
    _next = Timer(interval, () => unawaited(load()));
  }

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }

  static TableCode? _parse(String code) {
    try {
      return TableCode(value: code);
      // Realm's validation reports a bad value this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }
}
