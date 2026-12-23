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
      super(const TableLoading());

  final GuestOrderRepository _repository;
  final TableCode? _code;

  /// The code for orders, or `null` if there is no such table.
  TableCode? get code => state is TableFound ? _code : null;

  /// Asks the server for the table.
  Future<void> load() async {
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
