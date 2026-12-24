/// Where in the venue something is made.
enum PrepStation {
  /// Drinks, and everything else that is handed over the counter.
  bar,

  /// Food.
  kitchen;

  /// Parses a [PrepStation] from its [name].
  static PrepStation fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'station', 'Unknown PrepStation.'));
}
