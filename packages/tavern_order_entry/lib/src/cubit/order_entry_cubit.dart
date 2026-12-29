import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_entry_repository.dart';

/// How far an order is.
@immutable
sealed class const EntryProgress();

/// Somebody is still choosing.
final class const EntryOpen() extends EntryProgress;

/// The order is on its way.
final class const EntrySending() extends EntryProgress;

/// The server did not take the order, because of [error].
final class const EntryRefused(final ApiError error) extends EntryProgress {
  @override
  bool operator ==(Object other) =>
      other is EntryRefused && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// There was no answer, so nobody knows whether the order arrived. It stays as
/// it is until [OrderEntryCubit.retry] has found out.
final class const EntryUnsure() extends EntryProgress;

/// The order that somebody is taking.
@immutable
class const OrderEntry({
  /// What the guests want.
  required final Cart cart,

  /// Every table of the venue, or `null` if they never arrived.
  final List<BillTableDto>? tables,

  /// Where the guests sit, or `null` as long as nobody has said.
  final BillTableDto? table,

  /// Whether the venue no longer has the table where they sat, and nobody has
  /// chosen another one yet.
  final bool isTableGone = false,

  /// Whether it is for somebody without a table, who gives a name instead.
  final bool isWithoutTable = false,

  /// The menu, or `null` if it never arrived.
  final MenuDto? menu,

  /// Whether the menu is on its way.
  final bool isLoading = false,

  /// Why the menu did not arrive the last time.
  final ApiError? menuError,

  /// How far it is.
  final EntryProgress progress = const EntryOpen(),
}) {
  /// Whether nothing of it is at the server, as far as anybody knows.
  bool get isHere => progress is EntryOpen || progress is EntryRefused;

  /// Whether the order can change now. After a refusal, the newer menu comes
  /// first, or things could go from the order without anybody reading why.
  bool get canChange =>
      progress is EntryOpen || (progress is EntryRefused && !isLoading);

  @override
  bool operator ==(Object other) =>
      other is OrderEntry &&
      identical(other.tables, tables) &&
      other.table == table &&
      other.isTableGone == isTableGone &&
      other.isWithoutTable == isWithoutTable &&
      other.menu == menu &&
      other.isLoading == isLoading &&
      other.menuError == menuError &&
      other.cart == cart &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(
    tables,
    table,
    isTableGone,
    isWithoutTable,
    menu,
    isLoading,
    menuError,
    cart,
    progress,
  );
}

/// Takes one order after the other. It has to live as long as the staff member
/// is signed in, so that an order without an answer is not forgotten.
class OrderEntryCubit(
  final OrderEntryRepository _repository, {

  /// Called when the server no longer accepts this person.
  required final void Function() onRefused,
}) extends Cubit<OrderEntry> {
  this : super(OrderEntry(cart: Cart()));

  String _note = '';
  String _guestName = '';
  TakeOrderRequest? _sent;
  int _latestLoad = 0;

  /// What the bar and the kitchen should know. It changes only while the order
  /// can.
  String get note => _note;
  set note(String text) {
    if (state.canChange) {
      _note = text;
    }
  }

  /// Who gets an order without a table, as somebody has typed it. It changes only
  /// while the order can.
  String get guestName => _guestName;
  set guestName(String text) {
    if (state.canChange) {
      _guestName = text;
    }
  }

  /// Starts a new order for [table], or without one yet, and fetches the menu.
  /// An order that may have arrived stays instead, until somebody has found
  /// out. In a venue that has no tables, it is for somebody without one.
  void open(BillTableDto? table) {
    if (state.isHere) {
      _note = '';
      _guestName = '';
      // Without the old menu, or something could go from the order while
      // somebody is choosing.
      emit(
        OrderEntry(
          tables: state.tables,
          table: table,
          isWithoutTable: table == null && (state.tables?.isEmpty ?? false),
          cart: Cart(),
        ),
      );
      unawaited(loadMenu());
    }
  }

  /// Takes over which [tables] the venue has now. One that is gone can no longer
  /// be where the guests sit, unless the order is with the server already.
  void updateTables(List<BillTableDto> tables) {
    emit(
      OrderEntry(
        tables: tables,
        table: state.table,
        isTableGone: state.isTableGone,
        isWithoutTable: state.isWithoutTable,
        menu: state.menu,
        isLoading: state.isLoading,
        menuError: state.menuError,
        cart: state.cart,
        progress: state.progress,
      ),
    );
    _checkTable();
  }

  void _checkTable() {
    final OrderEntry(:tables, :table, :isHere) = state;
    if (!isHere || table == null || tables == null) {
      return;
    }
    final now = tables.where((other) => other.id == table.id).firstOrNull;
    emit(
      OrderEntry(
        tables: tables,
        table: now, // It can have another name.
        isTableGone: now == null,
        menu: state.menu,
        isLoading: state.isLoading,
        menuError: state.menuError,
        cart: state.cart,
        progress: state.progress,
      ),
    );
  }

  /// Fetches the menu. Only the answer to the last call counts.
  Future<void> loadMenu() async {
    final thisLoad = ++_latestLoad;
    _emit(isLoading: true);
    final result = await _repository.fetchMenu();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    switch (result) {
      case Ok(value: final menu):
        emit(
          OrderEntry(
            tables: state.tables,
            table: state.table,
            isTableGone: state.isTableGone,
            isWithoutTable: state.isWithoutTable,
            menu: menu,
            // What was sent has to stay the same until it is refused.
            cart: state.isHere
                ? state.cart.withMenu(menu, atAnyTime: true)
                : state.cart,
            progress: state.progress,
          ),
        );
      case Err(:final error):
        emit(
          OrderEntry(
            tables: state.tables,
            table: state.table,
            isTableGone: state.isTableGone,
            isWithoutTable: state.isWithoutTable,
            menu: state.menu,
            menuError: error,
            cart: state.cart,
            progress: state.progress,
          ),
        );
        _checkRefused(error);
    }
  }

  /// Says where the guests sit.
  void chooseTable(BillTableDto table) {
    if (state.canChange) {
      _emit(table: table, progress: const EntryOpen());
    }
  }

  /// Says that the order is for somebody without a table.
  void chooseNoTable() {
    if (state.canChange) {
      emit(
        OrderEntry(
          tables: state.tables,
          isWithoutTable: true,
          menu: state.menu,
          isLoading: state.isLoading,
          menuError: state.menuError,
          cart: state.cart,
        ),
      );
    }
  }

  /// Changes how many of [item] the guests want, as far as one order allows.
  void setQuantity(CartItem item, int quantity) {
    final cart = state.cart;
    final isNew = cart.quantityOf(item.id) == 0;
    if (state.canChange &&
        quantity <= maxOrderQuantity &&
        !(isNew && cart.quantities.length >= maxOrderLines)) {
      final changed = cart.withQuantity(item, quantity);
      final menu = state.menu; // Newer than what somebody looks at for a while.
      _emit(
        cart: menu == null ? changed : changed.withMenu(menu, atAnyTime: true),
        progress: const EntryOpen(),
      );
    }
  }

  /// Orders. Returns the order if the server took it, and does nothing while
  /// something is missing or the menu is on its way.
  Future<OrderDto?> send() async {
    final OrderEntry(:table, :cart, :isLoading, :isWithoutTable) = state;
    final total = cart.total;
    final name = isWithoutTable ? normalizePickupName(guestName) : null;
    if (!state.canChange ||
        isLoading ||
        (table == null && name == null) ||
        total == null) {
      return null;
    }
    return await _send(
      TakeOrderRequest(
        token: .random(),
        tableId: table?.id,
        pickupName: name,
        items: cart.toRequests(),
        note: normalizeOrderNote(note),
        expectedTotal: total,
      ),
      isRetry: false,
    );
  }

  /// Sends the same order again after there was no answer. It never orders
  /// twice. Returns the order if the server has it.
  Future<OrderDto?> retry() async {
    final sent = _sent;
    return state.progress is EntryUnsure && sent != null
        ? await _send(sent, isRetry: true)
        : null;
  }

  Future<OrderDto?> _send(
    TakeOrderRequest request, {
    required bool isRetry,
  }) async {
    _sent = request;
    _emit(progress: const EntrySending());
    final result = await _repository.take(request);
    if (isClosed) {
      return result.valueOrNull;
    }
    switch (result) {
      case Ok():
        _note = '';
        _guestName = '';
        emit(
          OrderEntry(
            tables: state.tables,
            menu: state.menu,
            isLoading: state.isLoading,
            menuError: state.menuError,
            cart: Cart(),
          ),
        );
      case Err(:final error) when _isDefinite(error, isRetry: isRetry):
        final menu = state.menu;
        _emit(
          cart: menu == null
              ? state.cart
              : state.cart.withMenu(menu, atAnyTime: true),
          progress: EntryRefused(error),
        );
        _checkTable(); // It can be gone since the order was sent.
        if (error.code == .conflict) {
          unawaited(loadMenu());
        }
      case Err():
        _emit(progress: const EntryUnsure());
    }
    if (result.errorOrNull case final error?) {
      _checkRefused(error);
    }
    return result.valueOrNull;
  }

  /// Whether the server has said no, and not only failed to say yes.
  ///
  /// It looks for the order before it looks at what is in it, so a no to that
  /// also holds for an earlier try. Any other no, such as one to the person or
  /// from something in between, says nothing about that one.
  static bool _isDefinite(ApiError error, {required bool isRetry}) =>
      switch (error.code) {
        .networkError ||
        .serviceUnavailable ||
        .internalError ||
        .rateLimited => false,
        .conflict || .notFound || .validationFailed => true,
        _ => !isRetry,
      };

  void _checkRefused(ApiError error) {
    if (error.code == .unauthorized || error.code == .forbidden) {
      onRefused();
    }
  }

  /// Changes a part of the state, and keeps the rest.
  void _emit({
    BillTableDto? table,
    bool? isLoading,
    Cart? cart,
    EntryProgress? progress,
  }) => emit(
    OrderEntry(
      tables: state.tables,
      table: table ?? state.table,
      isTableGone: table == null && state.isTableGone,
      isWithoutTable: table == null && state.isWithoutTable,
      menu: state.menu,
      isLoading: isLoading ?? state.isLoading,
      menuError: state.menuError,
      cart: cart ?? state.cart,
      progress: progress ?? state.progress,
    ),
  );
}
