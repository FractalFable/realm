import 'package:meta/meta.dart';

import 'random_code.dart';

/// The secret that shows a guest their own order, or their own reservation, and
/// nothing else.
///
/// The guest's app makes it before it sends the order. If the answer gets lost,
/// it sends the same order with the same token again, and the server knows that
/// this is not a second order.
@immutable
class OrderToken({required final String value}) {
  this {
    if (!_pattern.hasMatch(value)) {
      throw ArgumentError('Expected 22 URL-safe characters.', 'token');
    }
  }

  /// A new token from 128 random bits.
  factory OrderToken.random() => OrderToken(value: randomCode());

  /// Decodes and validates an [OrderToken] from a JSON string.
  factory OrderToken.fromJson(Object? json) => switch (json) {
    final String value => OrderToken(value: value),
    _ => throw ArgumentError('Expected a string.', 'token'),
  };

  static final RegExp _pattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

  /// Serializes this token as a string.
  String toJson() => value;

  @override
  bool operator ==(Object other) => other is OrderToken && other.value == value;

  @override
  int get hashCode => value.hashCode;

  /// Without the secret, which must not end up in a log.
  @override
  String toString() => 'OrderToken(...)';
}
