import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/fiscal_repository.dart';

/// What is known about the fiscal receipts.
@immutable
sealed class FiscalReceiptsState {
  const FiscalReceiptsState();
}

/// The receipts are on their way.
final class FiscalReceiptsLoading extends FiscalReceiptsState {
  /// Creates a loading state.
  const FiscalReceiptsLoading();
}

/// The receipts could not be fetched.
final class FiscalReceiptsFailure extends FiscalReceiptsState {
  /// Creates a failure caused by [error].
  const FiscalReceiptsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is FiscalReceiptsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The receipts as the server knew them last.
final class FiscalReceiptsReady extends FiscalReceiptsState {
  /// Creates a ready state.
  FiscalReceiptsReady(
    this.all, {
    this.isOutdated = false,
    Set<String> busy = const {},
  }) : busy = Set.unmodifiable(busy);

  /// Every receipt that staff may have to look at.
  final FiscalReceiptsDto all;

  /// Whether the last fetch failed.
  final bool isOutdated;

  /// The bills whose receipt somebody here is changing right now, and the
  /// [correctionKey] of each correction.
  final Set<String> busy;

  /// What a correction is called in [busy].
  static String correctionKey(FiscalCorrectionDto correction) =>
      'correction ${correction.id}';

  /// How many receipts and corrections wait for a staff member.
  int get needsStaff =>
      all.receipts.where((r) => r.needsStaff).length + all.corrections.length;

  @override
  bool operator ==(Object other) =>
      other is FiscalReceiptsReady &&
      other.all == all &&
      other.isOutdated == isOutdated &&
      setEquals(other.busy, busy);

  @override
  int get hashCode =>
      Object.hash(all, isOutdated, Object.hashAllUnordered(busy));
}

/// Keeps the fiscal receipts up to date, and changes them on the server.
class FiscalReceiptsCubit extends Cubit<FiscalReceiptsState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server says that this person may not do
  /// something, also after it has closed.
  FiscalReceiptsCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(const FiscalReceiptsLoading());

  final FiscalRepository _repository;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks, in case an event got lost.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches the receipts, and listens for changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _poll ??= Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    _signals ??= _repository.listen().listen((signal) {
      // A lost connection can mean that the server is gone.
      if (signal
          case LiveConnected() ||
              LiveLost() ||
              LiveReceived(
                event: LiveEvent(type: fiscalChangedEvent || billsChangedEvent),
              )) {
        unawaited(refresh());
      }
    });
  }

  /// Fetches the receipts. If it is fetching already, it does so once more
  /// after that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.receipts();
      _checkRefused(result);
      if (isClosed) {
        return;
      }
      final before = state;
      emit(switch ((result, before)) {
        (Ok(:final value), FiscalReceiptsReady(:final busy)) =>
          FiscalReceiptsReady(value, busy: busy),
        (Ok(:final value), _) => FiscalReceiptsReady(value),
        (Err(), FiscalReceiptsReady(:final all, :final busy)) =>
          FiscalReceiptsReady(all, isOutdated: true, busy: busy),
        (Err(:final error), _) => FiscalReceiptsFailure(error),
      });
    }
  }

  /// Sends [receipt] to the till again, or sooner. Set [isNotInTill] only if a
  /// person has looked there. Returns why it failed, or `null`.
  Future<ApiError?> retry(
    FiscalReceiptDto receipt, {
    bool isNotInTill = false,
  }) => _change(
    receipt.billId,
    () => _repository.retry(
      RetryFiscalReceiptRequest(
        receipt.billId,
        version: receipt.version,
        isNotInTill: isNotInTill,
      ),
    ),
  );

  /// Stops sending [receipt], because staff take care of it in the till. They
  /// must not make one there before this succeeds. Returns why it failed, or
  /// `null`.
  Future<ApiError?> finishByHand(FiscalReceiptDto receipt) => _change(
    receipt.billId,
    () => _repository.finishByHand(
      FiscalReceiptByHandRequest(receipt.billId, version: receipt.version),
    ),
  );

  /// Says that staff have made [correction] in the till. Returns why it failed,
  /// or `null`.
  Future<ApiError?> finishCorrection(FiscalCorrectionDto correction) => _change(
    FiscalReceiptsReady.correctionKey(correction),
    () => _repository.finishCorrection(correction.id),
  );

  /// Runs [send], and fetches the receipts after it. Does nothing if what [key]
  /// names is busy already, such as after a double tap.
  Future<ApiError?> _change(
    String key,
    Future<ApiResult<void>> Function() send,
  ) async {
    if (isClosed || _busy.contains(key)) {
      return null;
    }
    _setBusy({..._busy, key});
    final result = await send();
    _checkRefused(result);
    // Also after an error: a colleague may have been faster.
    await refresh();
    if (!isClosed) {
      _setBusy(_busy.difference({key}));
    }
    return result.errorOrNull;
  }

  Set<String> get _busy => switch (state) {
    FiscalReceiptsReady(:final busy) => busy,
    _ => const {},
  };

  void _setBusy(Set<String> busy) {
    if (state case FiscalReceiptsReady(:final all, :final isOutdated)) {
      emit(FiscalReceiptsReady(all, isOutdated: isOutdated, busy: busy));
    }
  }

  void _checkRefused(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    return await super.close();
  }
}
