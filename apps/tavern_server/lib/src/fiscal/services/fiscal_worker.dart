import 'dart:async';

import 'package:tavern_core/tavern_core.dart';

import '../fiscal_receipt.dart';
import '../pos_fiscal_provider.dart';
import '../repositories/fiscal_queue_repository.dart';

/// Sends closed bills to the venue's till, one after the other.
///
/// A bill whose sale the till may have is never sent again by itself. It stops
/// until staff have looked in the till.
class FiscalWorker(
  final FiscalQueueRepository _queue, {

  /// The venue's till, or `null` if there is no key for one.
  required final Future<PosFiscalProvider?> Function() _till,

  /// Called when a receipt has moved on, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Told about a failure that is not the till's, such as the database's.
  final void Function(Object error)? _onError,
  final Duration _pause = const Duration(seconds: 5),
}) {
  Timer? _timer;
  Future<void>? _running;
  bool _isStopped = false;

  /// Looks for receipts every few seconds from now on.
  void start() {
    _timer ??= Timer.periodic(_pause, (_) {
      _running ??= _runSafely().whenComplete(() => _running = null);
    });
  }

  /// Stops after the current step, so that no answer of the till gets lost.
  Future<void> stop() async {
    _isStopped = true;
    _timer?.cancel();
    await _running;
  }

  Future<void> _runSafely() async {
    try {
      await runOnce();
      // The next round has to come, whatever went wrong in this one.
      // ignore: avoid_catches_without_on_clauses
    } catch (e) {
      _onError?.call(e);
    }
  }

  /// Works on every receipt that is due.
  Future<void> runOnce() async {
    if (await _queue.stopLost()) {
      _onChanged?.call();
    }
    while (!_isStopped) {
      final receipt = await _queue.claim();
      if (receipt == null) {
        return;
      }
      if (receipt.tillId case final tillId?) {
        await _confirm(receipt, tillId);
      } else {
        await _send(receipt);
      }
      _onChanged?.call();
    }
  }

  Future<void> _send(ClaimedReceipt receipt) async {
    final (:sale, :problem, :detail) = await _queue.sale(receipt.billId);
    if (sale == null) {
      return await _queue.stop(receipt, problem!, detail);
    }
    final till = await _till();
    if (till == null) {
      return await _postpone(receipt, .credentials);
    }
    final sending = await _queue.startSending(receipt);
    if (sending == null) {
      return;
    }
    final String tillId;
    try {
      tillId = await till.createSale(sale);
    } on FiscalUnavailable catch (e) {
      return await _postpone(sending, .unavailable, e.detail);
    } on FiscalAccessDenied catch (e) {
      return await _postpone(sending, .credentials, e.detail);
    } on FiscalRefused catch (e) {
      return await _queue.stop(sending, .refused, e.detail);
    } on FiscalUnclear catch (e) {
      return await _queue.stop(sending, .unclear, e.detail);
    }
    await _keep(sending, tillId);
  }

  /// Notes the till's id of a sale. Nobody can find it out later, so a short
  /// trouble with the database must not lose it.
  Future<void> _keep(ClaimedReceipt receipt, String tillId) async {
    for (var tries = 1; tries <= 10; tries++) {
      try {
        if (await _queue.created(receipt, tillId)) {
          return;
        }
        break;
        // Whatever it is, the id has to be kept.
        // ignore: avoid_catches_without_on_clauses
      } catch (e) {
        _onError?.call(e);
        await Future<void>.delayed(_pause);
      }
    }
    _onError?.call(
      StateError(
        'The till has bill ${receipt.billId} as sale $tillId, but this could '
        'not be saved.',
      ),
    );
  }

  Future<void> _confirm(ClaimedReceipt receipt, String tillId) async {
    final till = await _till();
    if (till == null) {
      await _postpone(receipt, .credentials);
      return;
    }
    String? detail;
    try {
      var codes = await till.codesOf(tillId);
      if (codes == null) {
        try {
          await till.confirm(tillId);
        } on FiscalRefused catch (e) {
          // It may just not be ready yet, or be confirmed already.
          detail = e.detail;
        }
        codes = await till.codesOf(tillId);
      }
      if (codes != null) {
        await _queue.issued(receipt, codes);
        return;
      }
    } on FiscalAccessDenied catch (e) {
      return await _postpone(receipt, .credentials, e.detail);
    } on FiscalException catch (e) {
      return await _postpone(receipt, .unavailable, e.detail);
    }
    // The till may take a moment with a new sale, which is not a problem.
    await _postpone(
      receipt,
      receipt.attempts < 3 ? null : .unconfirmed,
      receipt.attempts < 3 ? null : detail,
    );
  }

  Future<void> _postpone(
    ClaimedReceipt receipt,
    FiscalProblem? problem, [
    String? detail,
  ]) => _queue.postpone(
    receipt,
    delay: delayAfter(receipt.attempts),
    problem: problem,
    detail: detail,
  );

  /// How long to wait after the try with this number: from 10 seconds, always
  /// doubled, to half an hour.
  static Duration delayAfter(int attempts) => attempts > 8
      ? const Duration(minutes: 30)
      : Duration(seconds: 10 << (attempts - 1));
}
