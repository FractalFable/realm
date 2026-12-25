import 'dart:io';

import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../payment_provider.dart';
import '../repositories/online_payment_repository.dart';

/// Lets guests pay their bill on the website, through the venue's own account
/// with a payment service.
class OnlinePaymentService(
  final OnlinePaymentRepository _payments, {

  /// The venue's key for the payment service, or `null`.
  required final Future<String?> Function() _loadKey,

  /// Makes a provider for a key, or `null` if it is not a key for one.
  required final PaymentProvider? Function(String key) _open,

  /// The name of the venue, which guests read on the payment page.
  required final Future<String> Function() _venueName,

  /// Where guests reach this server. Without it, they cannot come back.
  required final Uri? _publicUrl,

  /// Called after something has changed that staff see on a bill.
  final void Function()? _onChanged,
}) {
  /// What the payment service calls.
  static const notificationPath = '/api/v1/online-payments/notify';

  /// The provider for the key that was used last. It holds access tokens.
  (String, PaymentProvider)? _current;
  bool _isChecking = false;

  /// What the newest payments were opened with, by their ids. The admin may
  /// change the key while a guest is on the payment page.
  final Map<String, PaymentProvider> _openedWith = {};

  /// Whether guests can pay online now.
  Future<bool> isAvailable() async =>
      _publicUrl != null && await _provider() != null;

  Future<PaymentProvider?> _provider() async {
    final key = await _loadKey();
    if (key == null) {
      return null;
    }
    if (_current case (final last, final provider) when last == key) {
      return provider;
    }
    final provider = _open(key);
    _current = provider == null ? null : (key, provider);
    return provider;
  }

  /// The bill of a guest's newest order. If they have started to pay, this
  /// first asks the payment service how that is going.
  Future<MyBillDto> myBill(MyOrdersRequest request) async {
    final hashes = _hashes(request.tokens);
    // Guests see their bill soon, even if the payment service hangs.
    await _checkAll(await _payments.unpaidOf(hashes))
        .timeout(const Duration(seconds: 5), onTimeout: () => false);
    return await _payments.billOf(hashes);
  }

  /// Prepares the payment page for all that is due.
  Future<ApiResult<StartedOnlinePaymentDto>> start(
    StartOnlinePaymentRequest request,
  ) async {
    final provider = await _provider();
    final publicUrl = _publicUrl;
    if (provider == null || publicUrl == null) {
      return Err(_unavailable);
    }
    final hashes = _hashes(request.tokens);
    // Perhaps they have paid already, and only do not know it. Without a clear
    // answer, they could pay twice.
    final isClear = await _checkAll(await _payments.pendingOf(hashes))
        .timeout(const Duration(seconds: 20), onTimeout: () => false);
    if (!isClear) {
      return Err(_unavailable);
    }
    final started = await _payments.start(hashes, request.amount);
    if (started case Err(:final error)) {
      return Err(error);
    }
    final (:id, :tableCode) = started.valueOrNull!;
    try {
      final (:transactionId, :url) = await provider.open(
        PaymentOrder(
          id: id,
          amount: request.amount,
          description: _short(await _venueName()),
          email: request.email,
          languageCode: request.languageCode,
          validFor: OnlinePaymentRepository.validFor,
          returnUrl: publicUrl.resolve(
            tableCode == null ? '/' : '/t/${tableCode.value}',
          ),
          notificationUrl: publicUrl.resolve(notificationPath),
        ),
      );
      // Before the guest gets the address, so no payment is ever unknown here.
      await _payments.setTransaction(id, transactionId);
      _rememberProvider(id, provider);
      _onChanged?.call();
      return Ok(StartedOnlinePaymentDto(url));
    } on PaymentProviderException catch (e) {
      stderr.writeln('Online payment not started: ${e.reason}');
      await _giveUp(id);
      return Err(_unavailable);
    } on Object {
      // Or nobody else at the table could pay until it expires.
      await _giveUp(id);
      rethrow;
    }
  }

  /// Fails a payment that has no payment page. Never throws.
  Future<void> _giveUp(String id) async {
    try {
      await _payments.fail(id);
    } on Object catch (e) {
      stderr.writeln('Online payment $id not given up: ${e.runtimeType}');
    }
    // An earlier payment of the same guest has failed as well.
    _onChanged?.call();
  }

  void _rememberProvider(String id, PaymentProvider provider) {
    _openedWith[id] = provider;
    if (_openedWith.length > 1000) {
      _openedWith.remove(_openedWith.keys.first);
    }
  }

  /// Looks at a payment because somebody says that it has changed. Returns
  /// `false` if the payment service has to say so again later.
  ///
  /// Anybody can send that, so it is never more than a reason to ask.
  Future<bool> notified(String transactionId) async {
    final payment = await _payments.unpaid(transactionId.toLowerCase());
    return payment == null || await _check(payment);
  }

  /// Looks at the payments that nobody has heard about for a while, because a
  /// notification can get lost. Never throws.
  Future<void> checkUnpaid() async {
    if (_isChecking) {
      return;
    }
    _isChecking = true;
    try {
      await _checkAll(await _payments.unpaidNow());
    } on Object catch (e) {
      // Such as a database that is away. The next round tries again.
      stderr.writeln('Online payments not checked: ${e.runtimeType}');
    } finally {
      _isChecking = false;
    }
  }

  /// Checks a few [payments] at a time. Returns whether every answer was clear.
  Future<bool> _checkAll(List<UnpaidOnlinePayment> payments) async {
    var isClear = true;
    for (var i = 0; i < payments.length; i += 8) {
      final answers = await Future.wait(payments.skip(i).take(8).map(_check));
      isClear = isClear && !answers.contains(false);
    }
    return isClear;
  }

  /// Asks the payment service about [payment], and records what it says.
  /// Returns whether it gave a clear answer.
  Future<bool> _check(UnpaidOnlinePayment payment) async {
    final answer = await _ask(payment);
    if (answer == null) {
      return false;
    }
    if (answer.orderId != payment.id || answer.amount != payment.amount) {
      // Never counts, and somebody has to find out why.
      stderr.writeln(
        'Online payment ${payment.id} is for something else at the payment '
        'service: ${answer.amount}, order ${answer.orderId}.',
      );
      return true;
    }
    switch (answer.status) {
      case .paid:
        if (await _payments.settle(payment.id)) {
          _onChanged?.call();
        }
      case .failed:
        if (await _payments.fail(payment.id)) {
          _onChanged?.call();
        }
      case .pending:
        break;
    }
    return true;
  }

  /// Asks with the key that opened the payment, and then with the one of today,
  /// because a changed key can be for the same account or for another one.
  Future<ProviderPayment?> _ask(UnpaidOnlinePayment payment) async {
    for (final provider in {?_openedWith[payment.id], ?await _provider()}) {
      try {
        return await provider.check(payment.transactionId);
      } on PaymentProviderException catch (e) {
        stderr.writeln('Online payment ${payment.id} not checked: ${e.reason}');
      }
    }
    return null;
  }

  static List<List<int>> _hashes(List<OrderToken> tokens) => [
    for (final token in tokens) hashSecretToken(token.value),
  ];

  /// As much as every payment page has room for.
  static String _short(String text) =>
      text.length <= 100 ? text : String.fromCharCodes(text.runes.take(100));
}

final _unavailable = ApiError(
  code: .serviceUnavailable,
  message: 'Online payment does not work right now. No money has moved.',
);
