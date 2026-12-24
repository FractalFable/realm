import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/guest_order_repository.dart';
import '../storage/order_token_store.dart';

/// The guest's bill, and how far they are with paying it.
@immutable
class const BillState({
  /// What the table still has to pay, or `null` as long as nobody knows.
  final GuestBillDto? bill,

  /// Whether the payment page is on its way.
  final bool isStarting = false,

  /// Why the payment did not start.
  final ApiError? error,
}) {
  /// Whether there is something to pay now.
  bool get canPay => !isStarting && isDue;

  /// Whether something is left to pay.
  bool get isDue => (bill?.due.minorUnits ?? 0) > 0;

  /// Whether the server may soon have news about a payment.
  bool get isWaiting => isDue && bill?.onlinePayment == .pending;

  @override
  bool operator ==(Object other) =>
      other is BillState &&
      other.bill == bill &&
      other.isStarting == isStarting &&
      other.error == error;

  @override
  int get hashCode => Object.hash(bill, isStarting, error);
}

/// Shows the guest's bill, and sends them to the payment page. It asks the
/// server again every [interval] while somebody at the table is paying.
class BillCubit extends Cubit<BillState> {
  /// Creates a cubit without a bill; call [refresh].
  BillCubit(
    this._repository,
    this._tokens, {
    required this._open,
    this.interval = const Duration(seconds: 5),
  }) : super(const BillState());

  final GuestOrderRepository _repository;
  final OrderTokenStore _tokens;

  /// Leaves the app for the payment page.
  final void Function(Uri page) _open;

  /// How long to wait between two questions.
  final Duration interval;

  Timer? _next;
  Timer? _reopen;
  int _latestFetch = 0;

  /// Whether no bill has arrived since the last error.
  bool _isErrorNew = false;

  /// The address in [text], or `null` if no payment service would take it.
  static String? emailIn(String text) => switch (normalizeEmail(text)) {
    final email? when RegExp(r'@[^@]*[^@.]\.[^@.]+$').hasMatch(email) => email,
    _ => null,
  };

  /// Asks the server for the bill. After an error, the last one stays.
  Future<void> refresh() async {
    _next?.cancel();
    final tokens = _tokens.load();
    if (tokens.isEmpty || isClosed) {
      return;
    }
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetchBill(tokens);
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    if (result case Ok(value: MyBillDto(:final bill))) {
      emit(
        BillState(
          bill: bill,
          isStarting: state.isStarting,
          // It is about the first bill after it. Another one is old news.
          error: _isErrorNew || bill == state.bill ? state.error : null,
        ),
      );
      _isErrorNew = false;
    }
    if (state.isWaiting || !result.isOk) {
      _next = Timer(interval, () => unawaited(refresh()));
    }
  }

  /// Starts to pay all that is due, and opens the payment page. The payment
  /// service sends its receipt to [email], and shows [languageCode].
  Future<void> pay({
    required String email,
    required String languageCode,
  }) async {
    final BillState(:bill, :canPay) = state;
    final address = emailIn(email);
    final tokens = _tokens.load();
    if (bill == null || !canPay || address == null || tokens.isEmpty) {
      return;
    }
    emit(BillState(bill: bill, isStarting: true));
    final result = await _repository.startPayment(
      StartOnlinePaymentRequest(
        tokens: tokens,
        amount: bill.due,
        email: address,
        languageCode: languageCode,
      ),
    );
    if (isClosed) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        _open(value.redirectUrl);
        // The browser takes a moment to leave, and a second payment would end
        // this one. But the guest may also come back to this very page.
        _reopen = Timer(interval, () {
          emit(BillState(bill: state.bill));
          unawaited(refresh());
        });
      case Err(:final error):
        _isErrorNew = true;
        emit(BillState(bill: state.bill, error: error));
        await refresh();
    }
  }

  @override
  Future<void> close() {
    _next?.cancel();
    _reopen?.cancel();
    return super.close();
  }
}
