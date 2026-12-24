import 'package:meta/meta.dart';

import 'money.dart';
import 'random_code.dart';

/// How a guest paid a staff member.
enum PaymentMethod {
  /// Notes and coins.
  cash,

  /// A card, on the venue's own terminal.
  card;

  /// Parses a [PaymentMethod] from its [name].
  static PaymentMethod fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'method', 'Unknown PaymentMethod.'));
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
