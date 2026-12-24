import 'package:meta/meta.dart';

import 'money.dart';
import 'one_line.dart';
import 'random_code.dart';

/// How a guest paid.
enum PaymentMethod {
  /// Notes and coins.
  cash,

  /// A card, on the venue's own terminal.
  card,

  /// On the website, through the venue's payment provider. Only the server
  /// records this, once the provider has confirmed it.
  online;

  /// How a guest who paid like this can get money back: the same way, or in
  /// cash.
  List<PaymentMethod> get refundMethods => switch (this) {
    cash => const [cash],
    card => const [card, cash],
    online => const [online, cash],
  };

  /// Parses a [PaymentMethod] from its [name].
  static PaymentMethod fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'method', 'Unknown PaymentMethod.'));
}

/// How a guest's payment on the website is doing.
enum OnlinePaymentStatus {
  /// The guest has been sent to the payment page, and has not paid yet.
  pending,

  /// The provider has confirmed the money.
  paid,

  /// The guest gave up, or was refused. No money has moved.
  failed;

  /// Parses an [OnlinePaymentStatus] from its [name].
  static OnlinePaymentStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(
        name,
        'status',
        'Unknown OnlinePaymentStatus.',
      ));
}

/// Names one payment, so that sending it again never counts it twice.
///
/// The staff app makes it before it sends the payment, and keeps it until it
/// has an answer.
@immutable
class PaymentKey({required final String value}) {
  this {
    if (!_pattern.hasMatch(value)) {
      throw ArgumentError('Expected 22 URL-safe characters.', 'key');
    }
  }

  /// A new key from 128 random bits.
  factory PaymentKey.random() => PaymentKey(value: randomCode());

  /// Decodes and validates a [PaymentKey] from a JSON string.
  factory PaymentKey.fromJson(Object? json) => switch (json) {
    final String value => PaymentKey(value: value),
    _ => throw ArgumentError('Expected a string.', 'key'),
  };

  static final RegExp _pattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

  /// Serializes this key as a string.
  String toJson() => value;

  @override
  bool operator ==(Object other) => other is PaymentKey && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'PaymentKey($value)';
}

/// The most characters that the reason for a refund can have.
const maxRefundReasonLength = 200;

/// [input] as it is stored with a refund, or `null` if it is too long, looks
/// blank, or has characters that could make it look like another text.
String? normalizeRefundReason(String input) =>
    normalizeLine(input, maxLength: maxRefundReasonLength);

/// What the next of [people] pays when they share [due] equally. It is rounded
/// up, so the last one never pays more than the others.
Money equalShare(Money due, {required int people}) {
  if (people < 1) {
    throw ArgumentError.value(people, 'people', 'Expected at least one.');
  }
  return Money(
    minorUnits: (due.minorUnits + people - 1) ~/ people,
    currencyCode: due.currencyCode,
  );
}
