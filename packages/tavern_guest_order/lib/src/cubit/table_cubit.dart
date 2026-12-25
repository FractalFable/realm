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
  const TableTakeaway({required this.isOpen});

  /// Whether the venue is open, and takes orders.
  final bool isOpen;

  @override
  bool operator ==(Object other) =>
      other is TableTakeaway && other.isOpen == isOpen;

  @override
  int get hashCode => Object.hash(TableTakeaway, isOpen);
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

/// Finds the table that a guest scanned.
class TableCubit extends Cubit<TableState> {
  /// Creates a cubit for the scanned [code], which can be damaged; call [load].
  TableCubit(this._repository, {required String code})
    : _code = _parse(code),
      _isTakeaway = false,
      super(const TableLoading());

  /// Creates a cubit for a guest without a table, who orders to take away once
  /// [setOpen] has said that the venue is open.
  TableCubit.takeaway(this._repository)
    : _code = null,
      _isTakeaway = true,
      super(const TableLoading());

  final GuestOrderRepository _repository;
  final TableCode? _code;
  final bool _isTakeaway;

  /// The code for orders, or `null` if there is no such table.
  TableCode? get code => state is TableFound ? _code : null;

  /// Whether the guest can order now.
  bool get canOrder => switch (state) {
    TableFound() => true,
    TableTakeaway(:final isOpen) => isOpen,
    TableLoading() || TableUnknown() || TableFailure() => false,
  };

  /// Says whether the venue is open. That matters only without a table, because
  /// a guest at a table is already there.
  void setOpen({required bool isOpen}) {
    if (_isTakeaway) {
      emit(TableTakeaway(isOpen: isOpen));
    }
  }

  /// Asks the server for the table, if there is one to ask for.
  Future<void> load() async {
    if (_isTakeaway) {
      return;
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
