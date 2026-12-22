/// Reads [key] from [json] as a [T], or throws an [ArgumentError] naming the
/// field, so bad wire data never becomes a cast error.
T field<T>(Map<String, Object?> json, String key) => switch (json[key]) {
  final T value => value,
  final other => throw ArgumentError.value(other, key, 'Expected $T.'),
};

/// Reads [key] as a list and decodes each element with [decode].
List<T> listField<S, T>(
  Map<String, Object?> json,
  String key,
  T Function(S element) decode,
) => [
  for (final element in field<List<Object?>>(json, key))
    switch (element) {
      final S value => decode(value),
      final other => throw ArgumentError.value(other, key, 'Expected $S.'),
    },
];

/// Whether [a] and [b] hold equal elements in the same order.
bool listEquals<T>(List<T> a, List<T> b) =>
    a.length == b.length &&
    Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
