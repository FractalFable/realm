import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/bill_repository.dart';
import 'paid_bills_cubit.dart';

/// What the bills screen shows.
@immutable
class BillsState {
  /// Creates a state. Without [open], it is still loading.
  BillsState({
    this.open,
    this.isLive = false,
    this.error,
    Set<String> busy = const {},
    Map<String, RecordPaymentRequest> unanswered = const {},
    List<LostPayment> lost = const [],
  }) : busy = Set.unmodifiable(busy),
       unanswered = Map.unmodifiable(unanswered),
       lost = List.unmodifiable(lost);

  /// The open bills and the tables, or `null` if they never arrived.
  final OpenBillsDto? open;

  /// Whether changes arrive at once. If not, the screen asks now and then.
  final bool isLive;

  /// Why the last fetch failed. The [open] bills can then be out of date.
  final ApiError? error;

  /// The ids of the bills, and of the money to give back, that somebody here
  /// is changing right now.
  final Set<String> busy;

  /// By the id of its bill, the payment that may or may not be recorded,
  /// because its answer got lost.
  final Map<String, RecordPaymentRequest> unanswered;

  /// Payments that the waiter took, but that turned out not to be recorded.
  /// They stay here until somebody has seen them.
  final List<LostPayment> lost;

  /// The open bill with this [id], or `null`.
  BillDto? bill(String id) =>
      open?.bills.where((bill) => bill.id == id).firstOrNull;

  @override
  bool operator ==(Object other) =>
      other is BillsState &&
      other.isLive == isLive &&
      other.error == error &&
      other.open == open &&
      setEquals(other.busy, busy) &&
      mapEquals(other.unanswered, unanswered) &&
      listEquals(other.lost, lost);

  @override
  int get hashCode => Object.hash(
    isLive,
    error,
    open,
    Object.hashAllUnordered(busy),
    Object.hashAllUnordered(unanswered.keys),
  );
}

/// A payment without an answer that the server has refused in the end, and the
/// table that it was for.
typedef LostPayment = ({RecordPaymentRequest request, BillTableDto table});

/// What became of a payment.
@immutable
sealed class const PaymentResult(
  /// The payment that this is about. It is not the one that the waiter asked
  /// for if an earlier one without an answer had to be settled first.
  final RecordPaymentRequest request,
);

/// The money counts, exactly once.
final class const PaymentRecorded(super.request) extends PaymentResult;

/// The server has refused it, so nothing is recorded.
final class const PaymentRefused(super.request, final ApiError error)
    extends PaymentResult;

/// Nobody knows whether it is recorded. Paying the same again is safe.
final class const PaymentUnanswered(super.request, final ApiError error)
    extends PaymentResult;

/// Keeps the open bills up to date, takes payments, and moves bills.
///
/// It has to live as long as the person is signed in, not only as long as the
/// screen: it remembers the payments that never got an answer.
class BillsCubit extends Cubit<BillsState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server says that this person may not do
  /// something, also after it has closed.
  BillsCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(BillsState());

  final BillRepository _repository;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// The refunds whose answer got lost, for each [paidBills].
  final Map<int, RefundPaymentRequest> _refunds = {};

  /// Where the payments in [BillsState.unanswered] were taken, by their bill.
  final Map<String, BillTableDto> _tables = {};

  /// Fetches the bills, and listens for changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _emit(isLive: false);
    _poll ??= Timer.periodic(pollEvery, (_) {
      // No event says that a guest's time to pay online is over.
      final isOnline = state.open?.bills.any((bill) => bill.isPayingOnline);
      if (!state.isLive ||
          state.error != null ||
          _orphans.isNotEmpty ||
          (isOnline ?? false)) {
        unawaited(refresh());
      }
    });
    _signals ??= _repository.listen().listen((signal) {
      switch (signal) {
        case LiveConnected():
          _emit(isLive: true);
          unawaited(refresh());
        case LiveLost():
          _emit(isLive: false);
        case LiveReceived(:final event):
          if (event.type
              case ordersChangedEvent ||
                  billsChangedEvent ||
                  tablesChangedEvent) {
            unawaited(refresh());
          }
      }
    });
  }

  /// Fetches the bills. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  /// The payments without an answer whose bill is no longer open, so that the
  /// waiter cannot send them again.
  Iterable<RecordPaymentRequest> get _orphans => state.unanswered.values.where(
    (request) =>
        state.bill(request.billId) == null &&
        !state.busy.contains(request.billId),
  );

  /// Finds out what became of the [_orphans].
  Future<void> _settleOrphans() async {
    for (final request in _orphans.toList()) {
      if (_orphans.contains(request)) {
        _emit(busy: {...state.busy, request.billId});
        await _send(request);
        if (isClosed) {
          return;
        }
        _emit(busy: state.busy.difference({request.billId}));
      }
    }
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      _checkRefused(result);
      if (isClosed) {
        return;
      }
      switch (result) {
        case Ok(value: final open):
          emit(
            BillsState(
              open: open,
              isLive: state.isLive,
              busy: state.busy,
              unanswered: state.unanswered,
              lost: state.lost,
            ),
          );
          await _settleOrphans();
        case Err(:final error):
          _emit(error: error);
      }
    }
  }

  /// Records that a guest has paid [amount] of [bill]. Returns `null` without
  /// doing anything if that bill is busy.
  ///
  /// If an answer got lost, paying the same again sends the same payment, so
  /// that it never counts twice. Before any other payment, that one is sent
  /// again too. If it is recorded then, the other one is not sent at all.
  Future<PaymentResult?> pay(
    BillDto bill,
    PaymentMethod method,
    Money amount,
  ) => _whileBusy(bill.id, () async {
    _tables[bill.id] = bill.table;
    final earlier = state.unanswered[bill.id];
    if (earlier != null) {
      final result = await _send(earlier);
      final isSame = earlier.method == method && earlier.amount == amount;
      if (isSame || result is! PaymentRefused || isClosed) {
        return result;
      }
    }
    return await _send(
      RecordPaymentRequest(
        key: PaymentKey.random(),
        billId: bill.id,
        method: method,
        amount: amount,
      ),
    );
  });

  Future<PaymentResult> _send(RecordPaymentRequest request) async {
    final RecordPaymentRequest(:billId) = request;
    final wasUnanswered = state.unanswered.containsKey(billId);
    final answer = await _repository.pay(request);
    _checkRefused(answer);
    final result = switch (answer) {
      Ok() => PaymentRecorded(request),
      Err(:final error) when isRefusal(error) => PaymentRefused(request, error),
      Err(:final error) => PaymentUnanswered(request, error),
    };
    if (!isClosed) {
      final others = {...state.unanswered}..remove(billId);
      _emit(
        unanswered: result is PaymentUnanswered
            ? {...others, billId: request}
            : others,
        // Whoever undid it knows that it does not count.
        lost:
            wasUnanswered &&
                result is PaymentRefused &&
                result.error.fieldErrors['key'] != 'undone'
            ? [...state.lost, (request: request, table: _tables[billId]!)]
            : null,
      );
    }
    return result;
  }

  /// Forgets a [payment] that the waiter has seen in [BillsState.lost].
  void dismiss(LostPayment payment) => _emit(
    lost: [
      for (final other in state.lost)
        if (other != payment) other,
    ],
  );

  /// Moves [bill] to [table]. Returns why that failed, or `null`.
  Future<ApiError?> moveBill(BillDto bill, BillTableDto table) =>
      _change(bill.id, () => _repository.moveBill(bill.id, table.id));

  /// Moves [order] from [bill] to the bill of [table]. Returns why that failed,
  /// or `null`.
  Future<ApiError?> moveOrder(
    BillDto bill,
    OrderDto order,
    BillTableDto table,
  ) => _change(bill.id, () => _repository.moveOrder(order.id, table.id));

  /// Takes [quantity] pieces of [line] off [order], as they are on the screen.
  /// Returns why that failed, or `null`.
  Future<ApiError?> removeItem(
    BillDto bill,
    OrderDto order,
    OrderLineDto line,
    int quantity,
  ) => _change(
    bill.id,
    () => _repository.removeItem(
      RemoveOrderItemRequest(
        orderId: order.id,
        position: line.position!,
        quantity: quantity,
        seen: line.quantity,
      ),
    ),
  );

  /// Takes [percentOff] off [lines] of [bill], as it is on the screen, or
  /// nothing with 0. Returns why that failed, or `null`.
  Future<ApiError?> discount(
    BillDto bill,
    List<BillLine> lines,
    int percentOff,
  ) => _change(
    bill.id,
    () => _repository.discount(
      DiscountBillRequest(
        billId: bill.id,
        lines: lines,
        percentOff: percentOff,
        seenTotal: bill.total,
      ),
    ),
  );

  /// Says that [payment] of [bill] never happened. Returns why that failed, or
  /// `null`.
  Future<ApiError?> undo(BillDto bill, PaymentDto payment) =>
      _change(bill.id, () => _repository.undoPayment(payment.id!));

  /// Creates a cubit for the bills that are paid already.
  PaidBillsCubit paidBills() => PaidBillsCubit(
    _repository,
    unanswered: _refunds,
    onRefused: onRefused,
    onReopened: () {
      if (!isClosed) {
        unawaited(refresh());
      }
    },
  );

  /// Says that a guest has got [money] back. Returns why that failed, or
  /// `null`.
  Future<ApiError?> finishMoneyBack(MoneyBackDto money) =>
      _change(money.id, () => _repository.finishMoneyBack(money.id));

  Future<ApiError?> _change(
    String id,
    Future<ApiResult<void>> Function() send,
  ) async {
    // What is not even sent must never look like a success.
    ApiError? error = ApiError(code: .conflict, message: 'Busy.');
    await _whileBusy(id, () async {
      final result = await send();
      _checkRefused(result);
      error = result.errorOrNull;
    });
    return error;
  }

  /// Runs [change], and fetches the bills after it. Does nothing if the bill is
  /// busy already, such as after a double tap.
  Future<T?> _whileBusy<T>(String id, Future<T?> Function() change) async {
    if (isClosed || state.busy.contains(id)) {
      return null;
    }
    _emit(busy: {...state.busy, id});
    final result = await change();
    // Also after an error: a colleague may have been faster, or only the answer
    // got lost.
    await refresh();
    if (!isClosed) {
      _emit(busy: state.busy.difference({id}));
      await _settleOrphans();
    }
    return result;
  }

  void _checkRefused(ApiResult<void> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
  }

  /// Changes a part of the state, and keeps the rest.
  void _emit({
    bool? isLive,
    ApiError? error,
    Set<String>? busy,
    Map<String, RecordPaymentRequest>? unanswered,
    List<LostPayment>? lost,
  }) => emit(
    BillsState(
      open: state.open,
      isLive: isLive ?? state.isLive,
      error: error ?? state.error,
      busy: busy ?? state.busy,
      unanswered: unanswered ?? state.unanswered,
      lost: lost ?? state.lost,
    ),
  );

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}
