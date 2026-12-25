import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

/// The service that takes guests' money on the website, on its own page.
///
/// Every method throws only a [PaymentProviderException].
abstract interface class PaymentProvider {
  /// Prepares a payment page. No money moves until the guest pays there.
  Future<PaymentPage> open(PaymentOrder order);

  /// How the payment with this [transactionId] is doing, straight from the
  /// service. Only this can say that money has arrived: never a notification,
  /// nor the browser that comes back.
  Future<ProviderPayment> check(String transactionId);
}

/// What a guest is about to pay.
@immutable
class const PaymentOrder({
  /// Tavern's own UUID for this payment.
  required final String id,
  required final Money amount,

  /// What the guest reads on the page, such as the table.
  required final String description,
  required final String email,

  /// Two small letters.
  required final String languageCode,

  /// How long the guest can pay.
  required final Duration validFor,

  /// Where the browser goes afterwards.
  required final Uri returnUrl,

  /// What the service calls when something has changed.
  required final Uri notificationUrl,
});

/// A page that waits for the guest.
typedef PaymentPage = ({String transactionId, Uri url});

/// A payment as the service knows it.
typedef ProviderPayment = ({
  /// The [PaymentOrder.id] that it is for.
  String orderId,
  Money amount,
  OnlinePaymentStatus status,
});

/// Why the service did not do what it was asked to. [reason] is for the
/// server's log and for admins, and never has a key or something about the guest
/// in it.
@immutable
class const PaymentProviderException(
  final String reason, {

  /// What this says about the service, or `null` if it was not even asked.
  final ServiceProblem? problem = .failed,
}) implements Exception {
  @override
  String toString() => 'PaymentProviderException: $reason';
}
