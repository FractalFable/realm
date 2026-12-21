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
