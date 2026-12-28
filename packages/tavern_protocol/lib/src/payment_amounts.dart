import 'package:tavern_core/tavern_core.dart';

/// Decodes amounts in minor units by how they were paid. [name] is the field
/// that they are in.
Map<PaymentMethod, int> paymentAmountsFromJson(
  String name,
  Map<String, Object?> json,
) => {
  for (final MapEntry(:key, :value) in json.entries)
    .fromName(key): switch (value) {
      final int amount => amount,
      _ => throw ArgumentError.value(value, name, 'Expected int.'),
    },
};

/// Serializes [amounts] to JSON.
Map<String, Object?> paymentAmountsToJson(Map<PaymentMethod, int> amounts) => {
  for (final MapEntry(:key, :value) in amounts.entries) key.name: value,
};

/// Whether [a] and [b] have the same amounts, in any order.
bool paymentAmountsEqual(
  Map<PaymentMethod, int> a,
  Map<PaymentMethod, int> b,
) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
