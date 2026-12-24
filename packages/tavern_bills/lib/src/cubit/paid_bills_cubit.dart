import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/bill_repository.dart';

/// What the list of paid bills shows.
@immutable
class const PaidBillsState({
  /// The newest bills, and older ones that somebody asked for, or `null` if
  /// they never arrived.
  final PaidBillsDto? paid,

  /// Why the last fetch failed. [paid] can then be out of date.
  final ApiError? error,

  /// Whether something is on its way. Nothing else starts until it is back.
  final bool isBusy = false,
}) {
  @override
  bool operator ==(Object other) =>
      other is PaidBillsState &&
      other.paid == paid &&
      other.error == error &&
      other.isBusy == isBusy;

  @override
  int get hashCode => Object.hash(paid, error, isBusy);
}

/// Shows the paid bills, undoes their payments, and records refunds.
class PaidBillsCubit extends Cubit<PaidBillsState> {
  /// Creates a cubit that knows nothing yet; call [load].
  ///
  /// It calls [onRefused] when the server says that this person may not do
  /// something, and [onReopened] after a payment was undone.
  ///
  /// It keeps the refunds without an answer in `unanswered`, by the id of their
  /// payment. That can outlive this cubit, which ends with its screen.
  PaidBillsCubit(
    this._repository, {
    required this._unanswered,
    required this.onRefused,
    required this.onReopened,
  }) : super(const PaidBillsState());

  final BillRepository _repository;
  final Map<int, RefundPaymentRequest> _unanswered;

  /// Whether something has changed since the list arrived, so that its last
  /// bill may be open and nothing older can be asked for after it.
  bool _isStale = false;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// Called after a bill may have opened again.
  final void Function() onReopened;

  /// Fetches the newest bills.
  Future<void> load() => _whileBusy(_fetch);

  /// Fetches the bills that are older than those here.
  Future<void> loadMore() => _whileBusy(() async {
    final paid = state.paid;
    if (paid == null || paid.bills.isEmpty) {
      return;
    }
    await _fetch(_isStale ? const [] : paid.bills);
  });

  /// Says that [payment] never happened. Returns why that failed, or `null`.
  Future<ApiError?> undo(PaymentDto payment) async {
    final error = await _change(() => _repository.undoPayment(payment.id!));
    onReopened();
    return error;
  }

  /// The refund of [payment] that may or may not be recorded, because its
  /// answer got lost, or `null`.
  RefundPaymentRequest? unansweredOf(PaymentDto payment) =>
      _unanswered[payment.id];

  /// Records a refund. Returns why that failed, or `null`.
  ///
  /// Only an error that [isRefusal] says that nothing is recorded. After any
  /// other, send the same request again, and it never counts twice.
  Future<ApiError?> refund(RefundPaymentRequest request) => _change(() async {
    final result = await _repository.refund(request);
    final error = result.errorOrNull;
    if (error == null || isRefusal(error)) {
      _unanswered.remove(request.paymentId);
    } else {
      _unanswered[request.paymentId] = request;
    }
    return result;
  });

  Future<ApiError?> _change(Future<ApiResult<void>> Function() send) async {
    // What is not even sent must never look like a success.
    ApiError? error = ApiError(code: .conflict, message: 'Busy.');
    await _whileBusy(() async {
      final result = await send();
      _checkRefused(result);
      error = result.errorOrNull;
      // Also after an error: a colleague may have been faster. It starts from
      // the top, because the bill after which older ones come may be open now.
      _isStale = true;
      await _fetch();
    });
    return error;
  }

  Future<void> _fetch([List<PaidBillDto> before = const []]) async {
    if (isClosed) {
      return;
    }
    final result = await _repository.fetchPaid(after: before.lastOrNull?.id);
    _checkRefused(result);
    if (isClosed) {
      return;
    }
    if (before.isEmpty) {
      _isStale = _isStale && !result.isOk;
    } else if (result case Ok(value: PaidBillsDto(:final bills))
        when bills.isEmpty || bills.any(before.contains)) {
      // There were older ones, so a colleague has opened the last one again.
      return await _fetch();
    }
    emit(switch (result) {
      Ok(value: PaidBillsDto(:final bills, :final hasMore)) => PaidBillsState(
        paid: PaidBillsDto(bills: [...before, ...bills], hasMore: hasMore),
        isBusy: true,
      ),
      Err(:final error) => PaidBillsState(
        paid: state.paid,
        error: error,
        isBusy: true,
      ),
    });
  }

  Future<void> _whileBusy(Future<void> Function() run) async {
    if (isClosed || state.isBusy) {
      return;
    }
    emit(PaidBillsState(paid: state.paid, error: state.error, isBusy: true));
    await run();
    if (!isClosed) {
      emit(PaidBillsState(paid: state.paid, error: state.error));
    }
  }

  void _checkRefused(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
  }
}
